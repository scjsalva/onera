# frozen_string_literal: true

class Group < ApplicationRecord
  belongs_to :base_currency, class_name: "Currency", foreign_key: :base_currency_code,
                             primary_key: :code, inverse_of: :groups
  belongs_to :created_by, class_name: "User", optional: true, inverse_of: :created_groups

  has_many :group_memberships, dependent: :destroy
  # The people in the group. The shared fund's account is a member too, for
  # the ledger's sake, but not one of the people.
  has_many :users, -> { where(fund_account: false) }, through: :group_memberships
  has_one :fund, dependent: :destroy
  has_many :withdrawals, dependent: :destroy
  has_many :reminders, dependent: :delete_all
  has_many :expenses, dependent: :restrict_with_error
  has_many :settlements, dependent: :restrict_with_error
  has_many :activity_events, dependent: :destroy
  # Both reference the group, so deleting an empty one failed on a foreign key
  # rather than on anything the person could see or fix.
  has_many :invitations, dependent: :destroy
  has_many :notifications, dependent: :nullify
  has_one :budget, dependent: :destroy

  normalizes :name, with: ->(name) { name.strip }

  validates :name, presence: true, length: { maximum: 120 }
  validates :description, length: { maximum: 2_000 }

  scope :ordered, -> { order(:name, :id) }
  scope :active, -> { where(archived_at: nil) }

  def archived? = archived_at.present?

  def member_ids = group_memberships.pluck(:user_id)
end
