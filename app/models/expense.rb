# frozen_string_literal: true

class Expense < ApplicationRecord
  SPLIT_METHODS = %w[equal percentage fixed shares].freeze

  # Null for a personal expense; owner is set instead.
  belongs_to :group, optional: true
  belongs_to :owner, class_name: "User", optional: true
  belongs_to :category, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :voided_by, class_name: "User", optional: true
  belongs_to :held_by, class_name: "User", optional: true
  belongs_to :rate_locked_by, class_name: "User", optional: true
  belongs_to :installment_plan, optional: true
  belongs_to :currency, foreign_key: :currency_code, primary_key: :code, inverse_of: :expenses
  belongs_to :base_currency, class_name: "Currency", foreign_key: :base_currency_code,
                             primary_key: :code, inverse_of: false

  has_many :expense_payers, dependent: :destroy
  has_many :expense_participants, dependent: :destroy
  has_many :expense_splits, dependent: :destroy
  has_many :expense_fees, -> { order(:position) }, dependent: :destroy, inverse_of: :expense
  has_many :fund_fees, dependent: :nullify
  has_many :payers, through: :expense_payers, source: :user
  has_many :participants, through: :expense_participants, source: :user
  has_many :revisions, as: :revisable, dependent: :destroy
  has_many :budget_tags, dependent: :destroy

  accepts_nested_attributes_for :expense_payers, :expense_participants, allow_destroy: true

  normalizes :description, with: ->(value) { value.strip }

  validates :description, presence: true, length: { maximum: 200 }
  validates :notes, length: { maximum: 2_000 }
  validates :amount_minor, numericality: { greater_than: 0, only_integer: true }
  validates :base_amount_minor, numericality: { greater_than: 0, only_integer: true }
  validates :exchange_rate, numericality: { greater_than: 0 }
  validates :split_method, inclusion: { in: SPLIT_METHODS }
  validates :spent_on, presence: true

  validate :payer_amounts_match_total
  validate :split_amounts_match_total
  validate :people_belong_to_group

  scope :active, -> { where(voided_at: nil) }
  scope :personal, -> { where(group_id: nil) }
  scope :shared, -> { where.not(group_id: nil) }
  scope :voided, -> { where.not(voided_at: nil) }
  scope :unheld, -> { where(held_at: nil) }
  scope :recent_first, -> { order(spent_on: :desc, created_at: :desc, id: :desc) }
  scope :in_period, ->(from, to) { where(spent_on: from..to) }
  scope :involving, ->(user_id) {
    where(id: ExpenseSplit.where(user_id:).select(:expense_id))
      .or(where(id: ExpensePayer.where(user_id:).select(:expense_id)))
  }
  # Every expense someone can open: their groups', and outside groups the ones
  # they added or are on.
  scope :visible_to, lambda { |user|
    where(group_id: user.groups.select(:id))
      .or(where(group_id: nil, owner_id: user.id))
      .or(where(group_id: nil, id: ExpenseSplit.where(user_id: user.id).select(:expense_id)))
      .or(where(group_id: nil, id: ExpensePayer.where(user_id: user.id).select(:expense_id)))
  }
  scope :paid_by, ->(user_id) { where(id: ExpensePayer.where(user_id:).select(:expense_id)) }
  scope :shared_with, ->(user_id) { where(id: ExpenseSplit.where(user_id:).select(:expense_id)) }

  # An installment counts once its date arrives. Ordinary expenses count
  # whatever their date, as they always have.
  scope :arrived, -> { where("expenses.installment_plan_id IS NULL OR expenses.spent_on <= ?", Date.current) }
  scope :counted, -> { active.unheld.arrived }
  # Lists show what has arrived plus the first installment of every plan, so a
  # plan starting next month is still visible somewhere.
  scope :listed, lambda {
    where("expenses.installment_plan_id IS NULL OR expenses.spent_on <= ? OR expenses.installment_number = 1",
          Date.current)
  }

  scope :rate_locked, -> { where.not(rate_locked_at: nil) }
  scope :awaiting_rate_lock, -> { active.unheld.where(rate_locked_at: nil).where("currency_code <> base_currency_code") }

  def personal? = group_id.nil?

  def installment? = installment_plan_id.present?
  def upcoming? = installment? && spent_on > Date.current

  # A direct expense is one without a group that is shared with somebody.
  def direct? = group_id.nil? && expense_splits.map(&:user_id).uniq.size > 1
  def solo? = group_id.nil? && !direct?

  def voided? = voided_at.present?
  def active? = voided_at.nil?
  def held? = held_at.present?

  def rate_locked? = rate_locked_at.present?
  def native_currency? = currency_code == base_currency_code
  def custom_rate? = rate_source == "custom"

  # True while the base-currency figures on this expense are only a guide.
  def indicative_rate? = !native_currency? && !rate_locked?

  def amount = MoneyAmount.new(amount_minor, currency)
  def base_amount = MoneyAmount.new(base_amount_minor, base_currency)
  def converted? = currency_code != base_currency_code

  def share_for(user_id)
    split = expense_splits.detect { |s| s.user_id == user_id }
    split ? split.amount : MoneyAmount.zero(currency)
  end

  def base_share_for(user_id)
    split = expense_splits.detect { |s| s.user_id == user_id }
    split ? split.base_amount : MoneyAmount.zero(base_currency)
  end

  def paid_minor_for(user_id)
    expense_payers.select { |payer| payer.user_id == user_id }.sum(&:amount_minor)
  end

  def share_minor_for(user_id)
    expense_splits.select { |split| split.user_id == user_id }.sum(&:amount_minor)
  end

  # Positive: you are owed this much from this expense. Negative: you owe it.
  def net_for(user_id)
    MoneyAmount.new(paid_minor_for(user_id) - share_minor_for(user_id), currency)
  end

  def involves?(user_id)
    expense_payers.any? { |p| p.user_id == user_id } ||
      expense_splits.any? { |s| s.user_id == user_id }
  end

  def paid_by_label
    names = expense_payers.map { |payer| payer.user.name }
    case names.length
    when 0 then "Nobody"
    when 1 then names.first
    when 2 then names.join(" and ")
    else "#{names.first} and #{names.length - 1} others"
    end
  end

  private

  def payer_amounts_match_total
    payers = expense_payers.reject(&:marked_for_destruction?)
    return if payers.empty?

    total = payers.sum { |payer| payer.amount_minor.to_i }
    return if total == amount_minor

    errors.add(:base, "Payer amounts must add up to the expense total")
  end

  def split_amounts_match_total
    splits = expense_splits.reject(&:marked_for_destruction?)
    return if splits.empty?

    total = splits.sum { |split| split.amount_minor.to_i }
    return if total == amount_minor

    errors.add(:base, "Split amounts must add up to the expense total")
  end

  def people_belong_to_group
    return direct_expense_involves_only_friends if group.blank?

    member_ids = group.group_memberships.pluck(:user_id).to_set
    involved = (expense_payers.reject(&:marked_for_destruction?).map(&:user_id) +
                expense_participants.reject(&:marked_for_destruction?).map(&:user_id)).compact.uniq
    outsiders = involved.reject { |id| member_ids.include?(id) }
    return errors.add(:base, "Everyone on an expense must be a member of the group") if outsiders.any?

    sharing = expense_participants.reject(&:marked_for_destruction?).map(&:user_id)
    errors.add(:base, "A shared fund can pay for things but can't share in them") if group.fund && sharing.include?(group.fund.account_id)
  end

  def direct_expense_involves_only_friends
    return errors.add(:base, "An expense outside a group needs an owner") if owner_id.blank?

    involved = (expense_payers.reject(&:marked_for_destruction?).map(&:user_id) +
                expense_participants.reject(&:marked_for_destruction?).map(&:user_id)).compact.uniq
    allowed = ([ owner_id ] + owner.friends.ids).to_set
    outsiders = involved.reject { |id| allowed.include?(id) }
    return if outsiders.empty?

    errors.add(:base, "Outside a group you can only split with people you've added")
  end
end
