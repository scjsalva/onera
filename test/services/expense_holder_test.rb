# frozen_string_literal: true

require "test_helper"

class ExpenseHolderTest < ActiveSupport::TestCase
  setup do
    @john = create_user(name: "John", username: "johneh")
    @alice = create_user(name: "Alice", username: "aliceeh")
    @group = create_group(members: [ @john, @alice ], creator: @john, currency: "PHP")
    @expense = add_expense(group: @group, actor: @john, amount: "10000", currency_code: "JPY",
                           payers: [ { user_id: @john.id, amount: "10000" } ],
                           participants: [ @john, @alice ].map { |u| { user_id: u.id } })
  end

  def holder = ExpenseHolder.new(expense: @expense, actor: @john)

  test "a held foreign expense is left out of locking rates" do
    holder.hold

    assert_empty RateLocker.pending_for(@group)
    refute @expense.reload.rate_locked?
  end

  test "released, a locked expense waits for a new lock like a new one" do
    RateLocker.call(group: @group, actor: @john, rates: { "JPY" => "0.41" })
    holder.hold

    holder.release

    refute @expense.reload.rate_locked?
    assert_equal [ "JPY" ], RateLocker.pending_for(@group).map { |pending| pending.currency.code }
  end

  test "the other person hears about the hold and the release" do
    assert_difference -> { Notification.where(user: @alice, kind: %w[expense.held expense.released]).count }, 2 do
      holder.hold
      holder.release
    end
  end

  test "a voided expense can't be held" do
    ExpenseVoider.call(expense: @expense, actor: @john)

    refute holder.hold.success?
  end
end
