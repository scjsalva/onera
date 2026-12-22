# frozen_string_literal: true

# The current user's position across every group they belong to, presented in
# their own primary currency.
#
# Group ledgers stay in their own currencies; this converts for display only.
# Where a group still has unlocked foreign expenses the figure is an estimate,
# and #estimated? tells the view to say so.
class DashboardCalculator
  GroupSummary = Struct.new(:group, :calculator, :consolidation, :display_currency, keyword_init: true) do
    def total_spend = consolidation.total_spend
    def estimated? = consolidation.estimated?

    def paid_minor = consolidation.paid_minor(viewer_id)
    def share_minor = consolidation.share_minor(viewer_id)

    def net_minor = consolidation.entry_for(viewer_id)&.net_minor.to_i
    def members = calculator.members
    def paid = MoneyAmount.new(paid_minor, display_currency)
    def share = MoneyAmount.new(share_minor, display_currency)
    def net = MoneyAmount.new(net_minor, display_currency)

    attr_accessor :viewer_id
  end

  Counterparty = Struct.new(:user, :net_minor, :currency, :breakdown, keyword_init: true) do
    def net = MoneyAmount.new(net_minor, currency)
    def owed? = net_minor.positive?
    def owing? = net_minor.negative?
  end

  BreakdownLine = Struct.new(:group, :net_minor, :currency, keyword_init: true) do
    def net = MoneyAmount.new(net_minor, currency)
  end

  def initialize(user, display_currency: nil)
    @user = user
    @display_currency = display_currency || user.preferred_currency
  end

  attr_reader :user, :display_currency

  # Active groups only: an archived group's balances leave your totals, which
  # is the point of archiving one.
  def groups
    @groups ||= user.groups.active.ordered.includes(:base_currency).to_a
  end

  # Everything the person has ever been in. Archiving hides a group from what
  # you are owed, but its spending is still part of where your money went.
  def all_group_ids
    @all_group_ids ||= user.groups.ids
  end

  def group_summaries
    @group_summaries ||= begin
      batch = BalanceCalculator::Batch.new(groups)
      ids = groups.map(&:id)
      expenses = Expense.counted.where(group_id: ids).includes(:currency, :expense_payers, :expense_splits).group_by(&:group_id)
      settlements = Settlement.active.where(group_id: ids).includes(:currency).group_by(&:group_id)

      groups.map do |group|
        calculator = batch.for(group)
        summary = GroupSummary.new(
          group:, calculator:,
          consolidation: calculator.consolidated(display_currency, expenses: expenses.fetch(group.id, []),
                                                                   settlements: settlements.fetch(group.id, [])),
          display_currency:
        )
        summary.viewer_id = user.id
        summary
      end
    end
  end

  # Where your money went: every counted expense you paid towards or share,
  # in any group you have been in (archived ones too) or in none. Every figure
  # below is built from these, each at its own stored conversion, so the
  # totals and the charts agree with each other.
  def spending
    Expense.counted.where(group_id: all_group_ids).or(Expense.counted.personal).involving(user.id)
  end

  def total_spend = in_display(spending.group(:base_currency_code).sum(:base_amount_minor))
  def personal_spend = in_display(spending.personal.group(:base_currency_code).sum(:base_amount_minor))

  def total_paid
    in_display(ExpensePayer.joins(:expense).merge(spending).where(user_id: user.id)
                           .group("expenses.base_currency_code").sum(:base_amount_minor))
  end

  def total_share
    in_display(ExpenseSplit.joins(:expense).merge(spending).where(user_id: user.id)
                           .group("expenses.base_currency_code").sum(:base_amount_minor))
  end

  def direct_ledger = @direct_ledger ||= DirectLedger.new(user)

  def owed_to_you = MoneyAmount.new(counterparties.select(&:owed?).sum(&:net_minor), display_currency)
  def you_owe = MoneyAmount.new(-counterparties.select(&:owing?).sum(&:net_minor), display_currency)
  def net_balance = MoneyAmount.new(counterparties.sum(&:net_minor), display_currency)

  def estimated? = group_summaries.any?(&:estimated?)

  # Who the current user owes and who owes them, netted per person across
  # every group, with the per-group breakdown kept for the detail view.
  # Presentation only - the underlying group debts are untouched.
  def counterparties
    @counterparties ||= begin
      totals = Hash.new(0)
      breakdown = Hash.new { |hash, key| hash[key] = [] }

      group_summaries.each do |summary|
        summary.calculator.currencies.each do |currency|
          next unless summary.calculator.active_in?(currency.code)

          # Without a rate the debt can't be added up, and counting it as zero
          # would hide it - it's left out and named instead.
          if summary.consolidation.missing_rates.include?(currency)
            unconvertible << currency.code
            next
          end

          summary.consolidation.pairwise(currency.code).each do |from_id, to_id, amount|
            if from_id == user.id
              totals[to_id] -= amount
              breakdown[to_id] << BreakdownLine.new(group: summary.group, net_minor: -amount, currency: display_currency)
            elsif to_id == user.id
              totals[from_id] += amount
              breakdown[from_id] << BreakdownLine.new(group: summary.group, net_minor: amount, currency: display_currency)
            end
          end
        end
      end

      # Debts from expenses that belong to no group sit outside every group
      # summary, so they are folded in here or they would be invisible.
      direct_ledger.debts_for_me.each do |debt|
        amount = convert_to_display(debt.amount_minor, debt.currency.code)
        next if amount.nil? || amount.zero?

        other, signed = debt.from_user.id == user.id ? [ debt.to_user, -amount ] : [ debt.from_user, amount ]
        totals[other.id] += signed
        breakdown[other.id] << BreakdownLine.new(group: nil, net_minor: signed, currency: display_currency)
      end

      people = User.where(id: totals.keys).index_by(&:id)
      totals.filter_map do |user_id, net|
        next if net.zero? || people[user_id].nil?

        Counterparty.new(user: people[user_id], net_minor: net, currency: display_currency,
                         breakdown: merge_breakdown(breakdown[user_id]))
      end.sort_by { |c| [ -c.net_minor.abs, c.user.name ] }
    end
  end

  def recent_expenses(limit: 8, filter: ExpenseFilter.new)
    ExpenseQuery.new(visible_expenses.listed.involving(user.id), filter:).call
                .recent_first.limit(limit)
                .includes(:group, :category, :currency, :base_currency,
                          expense_payers: :user, expense_splits: :user)
  end

  def recent_settlements(limit: 6)
    Settlement.active.where(group_id: groups.map(&:id)).involving(user.id)
              .recent_first.limit(limit)
              .includes(:group, :payer, :recipient, :currency)
  end

  def recent_activity(limit: 12)
    ActivityEvent.for_groups(groups.map(&:id)).recent_first.limit(limit).includes(:actor, :group)
  end

  # Everything this person can see: their groups' expenses plus their own
  # personal ones.
  def visible_expenses
    Expense.where(group_id: all_group_ids).or(Expense.where(group_id: nil).visible_to(user))
  end

  # Spending by group, by category and by month, in the display currency.
  def spend_by_group
    groups = Group.where(id: all_group_ids).index_by(&:id)
    rows = spending.where.not(group_id: nil).group(:group_id, :base_currency_code).sum(:base_amount_minor)

    aggregate_by(rows) { |group_id, _| groups[group_id] }
      .sort_by { |(_, total)| -total.minor }
  end

  # What a total is made of, per group and outside groups, largest first.
  def paid_by_place = by_place(ExpensePayer.joins(:expense).merge(spending).where(user_id: user.id))
  def share_by_place = by_place(ExpenseSplit.joins(:expense).merge(spending).where(user_id: user.id))
  def spend_by_place = by_place(spending)

  # Whether any of that spending is at an estimated rate.
  def spending_estimated?
    spending.where(rate_source: "indicative").or(spending.where.not(base_currency_code: display_currency.code)).exists?
  end

  def spend_by_category(filter: ExpenseFilter.new)
    rows = ExpenseQuery.new(spending, filter:).call
                       .group("categories.name", "expenses.base_currency_code")
                       .sum("expenses.base_amount_minor")

    aggregate_by(rows) { |name, _| name || "Uncategorised" }
      .sort_by { |(_, total)| -total.minor }
  end

  def spend_by_month(months: 6, filter: ExpenseFilter.new)
    start = months.months.ago.beginning_of_month.to_date
    rows = ExpenseQuery.new(spending.where(spent_on: start..), filter:).call
                       .group(Arel.sql("date_trunc('month', expenses.spent_on)"), "expenses.base_currency_code")
                       .sum("expenses.base_amount_minor")

    buckets = aggregate_by(rows) { |month, _| month.to_date.beginning_of_month }
    (0...months).map { |offset| (months - 1 - offset).months.ago.beginning_of_month.to_date }
                .map { |month| [ month, buckets[month] || MoneyAmount.zero(display_currency) ] }
  end

  # Currencies left out of the totals above because nothing could convert them
  # yet. Populated as the totals are worked out, so read it after them.
  def unconvertible = @unconvertible ||= Set.new

  private

  # { currency_code => minor } folded into one display-currency amount.
  def in_display(sums)
    MoneyAmount.new(sums.sum { |code, minor| convert_to_display(minor, code).to_i }, display_currency)
  end

  # Nil when there is no rate to convert with. A fresh database has no rates in
  # it at all, so this is the ordinary state on day one, not an exotic one -
  # and a total that cannot be worked out is left out and named rather than
  # quietly counted as zero.
  def convert_to_display(minor, currency_code)
    currency = currency_cache[currency_code]
    return 0 if currency.nil?
    return minor.to_i if currency.code == display_currency.code

    CurrencyConverter.call(amount_minor: minor.to_i, from: currency, to: display_currency).amount_minor
  rescue ArgumentError
    unconvertible << currency.code
    nil
  end

  # Rows come back keyed by [something, currency_code]; fold them into the
  # display currency so mixed-currency spend can be compared.
  def aggregate_by(rows)
    rows.each_with_object({}) do |((dimension, currency_code), minor), memo|
      currency = currency_cache[currency_code]
      next if currency.nil?

      converted = convert_to_display(minor, currency_code)
      next if converted.nil?

      key = yield(dimension, currency_code)
      memo[key] = MoneyAmount.new((memo[key]&.minor).to_i + converted, display_currency)
    end
  end

  def currency_cache = @currency_cache ||= Currency.all.index_by(&:code)

  def by_place(relation)
    names = Group.where(id: all_group_ids).pluck(:id, :name).to_h
    rows = relation.group("expenses.group_id", "expenses.base_currency_code").sum(:base_amount_minor)

    aggregate_by(rows) { |group_id, _| names[group_id] || "Outside groups" }.sort_by { -it.last.minor }
  end

  def merge_breakdown(lines)
    lines.group_by(&:group).map do |group, group_lines|
      BreakdownLine.new(group:, net_minor: group_lines.sum(&:net_minor), currency: display_currency)
    end.reject { |line| line.net_minor.zero? }.sort_by { |line| -line.net_minor.abs }
  end
end
