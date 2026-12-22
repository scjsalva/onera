# frozen_string_literal: true

# A User is one real person, globally, across every group they appear in.
#
# There is no authentication yet; `Current.user` is established from a session
# user picker. When authentication arrives it should replace only how
# Current.user is set - this record stays the domain identity.
class User < ApplicationRecord
  EMAIL_FORMAT = URI::MailTo::EMAIL_REGEXP

  # No :recoverable - recovery is by offline code, so the app needs no mail
  # service to be usable. No :validatable either: it insists on an email, and
  # here email is optional until someone chooses to add one.
  devise :database_authenticatable, :rememberable

  USERNAME_FORMAT = /\A[a-z0-9][a-z0-9._-]{2,29}\z/

  # Sign in with either. Devise looks this up through :login.
  attr_writer :login

  def login = @login || username || email

  # One fixed admin, by username: usernames cannot change once chosen.
  ADMIN_USERNAME = ENV.fetch("ADMIN_USERNAME", "scjsalva")
  def admin? = username == ADMIN_USERNAME && archived_at.nil?

  belongs_to :preferred_currency, class_name: "Currency", foreign_key: :preferred_currency_code,
                                  primary_key: :code, inverse_of: false

  has_many :sent_friend_requests, class_name: "Friendship", foreign_key: :requester_id,
                                  inverse_of: :requester, dependent: :destroy
  has_many :received_friend_requests, class_name: "Friendship", foreign_key: :addressee_id,
                                      inverse_of: :addressee, dependent: :destroy

  has_many :recovery_codes, dependent: :delete_all
  has_many :notifications, dependent: :delete_all
  has_many :reminders_received, class_name: "Reminder", foreign_key: :recipient_id, dependent: :delete_all, inverse_of: :recipient
  has_many :reminders_sent, class_name: "Reminder", foreign_key: :sender_id, dependent: :delete_all, inverse_of: :sender
  has_many :budgets, foreign_key: :owner_id, inverse_of: :owner, dependent: :destroy
  has_many :budget_members, dependent: :destroy
  has_many :budget_tags, dependent: :destroy

  has_many :group_memberships, dependent: :destroy
  has_many :groups, through: :group_memberships
  has_many :created_groups, class_name: "Group", foreign_key: :created_by_id,
                            inverse_of: :created_by, dependent: :nullify

  has_many :expense_payers, dependent: :restrict_with_error
  has_many :expense_participants, dependent: :restrict_with_error
  has_many :expense_splits, dependent: :restrict_with_error
  has_many :expense_fees, dependent: :restrict_with_error
  has_one :fund, foreign_key: :account_id, inverse_of: :account, dependent: :restrict_with_error
  has_many :held_funds, class_name: "Fund", foreign_key: :holder_id, inverse_of: :holder, dependent: :restrict_with_error
  has_many :withdrawals, foreign_key: :withdrawn_by_id, inverse_of: :withdrawn_by, dependent: :restrict_with_error
  has_many :created_withdrawals, class_name: "Withdrawal", foreign_key: :created_by_id, inverse_of: :created_by,
                                 dependent: :nullify
  has_many :fund_fees, dependent: :restrict_with_error
  has_many :created_fund_fees, class_name: "FundFee", foreign_key: :created_by_id, inverse_of: :created_by,
                               dependent: :nullify
  has_many :paid_expenses, through: :expense_payers, source: :expense
  has_many :shared_expenses, through: :expense_splits, source: :expense

  has_many :settlements_made, class_name: "Settlement", foreign_key: :payer_id,
                              inverse_of: :payer, dependent: :restrict_with_error
  has_many :settlements_received, class_name: "Settlement", foreign_key: :recipient_id,
                                  inverse_of: :recipient, dependent: :restrict_with_error

  # The bookkeeping columns. Nobody is destroyed in normal use - see
  # UserAnonymizer - but every foreign key still needs an owner here, or a
  # destroy from the console dies at the database instead of saying why.
  # Money is restricted; a byline is nulled; an invite goes with its sender.
  has_many :owned_expenses, class_name: "Expense", foreign_key: :owner_id,
                            inverse_of: :owner, dependent: :restrict_with_error
  has_many :created_expenses, class_name: "Expense", foreign_key: :created_by_id,
                              inverse_of: :created_by, dependent: :restrict_with_error
  has_many :voided_expenses, class_name: "Expense", foreign_key: :voided_by_id,
                             inverse_of: :voided_by, dependent: :nullify
  has_many :held_expenses, class_name: "Expense", foreign_key: :held_by_id,
                           inverse_of: :held_by, dependent: :nullify
  has_many :rate_locked_expenses, class_name: "Expense", foreign_key: :rate_locked_by_id,
                                  inverse_of: :rate_locked_by, dependent: :nullify
  has_many :created_settlements, class_name: "Settlement", foreign_key: :created_by_id,
                                 inverse_of: :created_by, dependent: :restrict_with_error
  has_many :voided_settlements, class_name: "Settlement", foreign_key: :voided_by_id,
                                inverse_of: :voided_by, dependent: :nullify
  has_many :sent_invitations, class_name: "Invitation", foreign_key: :created_by_id,
                              inverse_of: :created_by, dependent: :destroy
  has_many :acted_notifications, class_name: "Notification", foreign_key: :actor_id,
                                 inverse_of: :actor, dependent: :nullify
  has_many :activity_events, foreign_key: :actor_id, inverse_of: :actor, dependent: :nullify
  has_many :revisions, foreign_key: :actor_id, inverse_of: :actor, dependent: :nullify
  has_many :uploaded_payment_proofs, class_name: "PaymentProof", foreign_key: :uploaded_by_id,
                                     inverse_of: :uploaded_by, dependent: :nullify

  normalizes :email, with: ->(email) { email.strip.downcase.presence }
  normalizes :name, with: ->(name) { name.strip }
  normalizes :username, with: ->(username) { username.strip.downcase.presence }

  validates :name, presence: true, length: { maximum: 120 }
  validates :username, presence: true,
                       format: { with: USERNAME_FORMAT,
                                 message: "must be 3-30 characters: letters, numbers, dots, dashes or underscores" },
                       uniqueness: { case_sensitive: false }
  # Optional, but must be usable and unique when given - it is a login too.
  validates :email, format: { with: EMAIL_FORMAT }, allow_blank: true,
                    uniqueness: { case_sensitive: false }, length: { maximum: 255 }
  validates :password, length: { minimum: 8 }, allow_nil: true
  validates :password, confirmation: true
  validate :date_of_birth_is_in_the_past

  scope :ordered, -> { order(:name, :id) }
  # Anonymized people are excluded from everywhere you pick a person. They
  # still resolve through their associations, so expenses and group
  # membership keep working.
  # A shared fund's account is never a person either.
  scope :active, -> { where(archived_at: nil, fund_account: false) }
  scope :archived, -> { where.not(archived_at: nil) }

  def archived? = archived_at.present?

  # Shut out by the admin, but still themselves on every record, and can be
  # let back in.
  def revoked? = revoked_at.present?

  # Devise checks this before signing anyone in, and on every request after,
  # so a revoked person is signed out wherever they are. A closed account
  # keeps its row for the sake of the expenses that reference it, but can
  # never be used again.
  def active_for_authentication? = super && !archived? && !revoked?

  def inactive_message
    if archived? then :account_closed
    elsif revoked? then :access_revoked
    else super
    end
  end

  def unused_recovery_codes = recovery_codes.unused.count
  def recovery_codes_issued? = recovery_codes.exists?

  # Derived, never stored - a stored age is wrong the day after it is written.
  def age(on: Date.current)
    return if date_of_birth.blank?

    on.year - date_of_birth.year - (on.strftime("%m%d") < date_of_birth.strftime("%m%d") ? 1 : 0)
  end

  AVATAR_HOST = "https://api.dicebear.com/9.x"

  # A small, deliberately different-looking set. Each is a keyless endpoint on
  # the avatar service, so choosing one costs nothing and needs no account.
  AVATAR_STYLES = {
    "notionists-neutral" => "Sketch",
    "adventurer-neutral" => "Character",
    "thumbs" => "Thumb",
    "bottts-neutral" => "Robot",
    "fun-emoji" => "Emoji",
    "shapes" => "Shapes",
    "identicon" => "Pattern"
  }.freeze

  DEFAULT_AVATAR_STYLE = "notionists-neutral"

  # Sixteen fixed identity colours - eight deep, eight pale. Fixed rather than
  # themed, because a person should be the same colour in light and dark.
  AVATAR_TONES = (1..16).to_a.freeze
  DARK_TEXT_TONES = (9..16).to_a.freeze

  validates :avatar_style, inclusion: { in: AVATAR_STYLES.keys }
  validates :avatar_tone, inclusion: { in: AVATAR_TONES }, allow_nil: true

  # Chosen if they picked one, otherwise derived so nobody starts grey.
  def tone_number = avatar_tone || (id % AVATAR_TONES.length) + 1

  def tone_class = "bg-avatar-#{tone_number}"

  # Pale backgrounds cannot carry white initials.
  def tone_text_class = DARK_TEXT_TONES.include?(tone_number) ? "text-ink-900" : "text-white"

  # Deterministic from the seed, so the same person is the same face on every
  # device with nothing stored anywhere. If the service is unreachable the
  # initials underneath show instead - this is decoration, not a dependency.
  def avatar_url(size: 96, style: nil)
    return nil if archived?

    chosen = style.presence || avatar_style.presence || DEFAULT_AVATAR_STYLE

    "#{AVATAR_HOST}/#{chosen}/svg?" + {
      seed: avatar_seed_value,
      size:,
      backgroundColor: "transparent",
      radius: 50
    }.to_query
  end

  def avatar_seed_value = avatar_seed.presence || username.presence || "user-#{id}"

  # A new face without changing anything anyone else sees about you.
  def reroll_avatar! = update!(avatar_seed: SecureRandom.hex(6))

  def initials
    # Anonymized people all share a name, so their initials come from their
    # number instead - two of them must never look like the same person.
    return "R#{archived_ordinal}" if archived?

    name.split.first(2).map { |part| part[0] }.join.upcase
  end

  def member_of?(group) = group_memberships.exists?(group_id: group.id)

  # Everyone you have actually connected with. This is the whole of what one
  # person can see of another outside a shared group.
  def friends
    User.active.where(id: Friendship.accepted.involving(self)
                                    .pluck(:requester_id, :addressee_id).flatten.uniq - [ id ])
  end

  def friends_with?(other) = other && Friendship.between(self, other)&.accepted? || false

  def friend_request_pending_with?(other) = other && Friendship.between(self, other)&.pending? || false

  def incoming_friend_requests = received_friend_requests.pending.includes(:requester)
  def outgoing_friend_requests = sent_friend_requests.pending.includes(:addressee)

  # People you may put on an expense that has no group: yourself and your
  # friends. A shared group widens this inside that group only.
  def taggable_people = User.active.where(id: [ id ] + friends.ids)

  def needs_email? = email.blank?

  # Devise's lookup, widened so one field accepts either identifier.
  def self.find_for_database_authentication(conditions)
    login = conditions[:login].to_s.strip.downcase
    return nil if login.blank?

    active.where("lower(username) = :login OR lower(email) = :login", login:).first
  end

  private

  def date_of_birth_is_in_the_past
    return if date_of_birth.blank? || date_of_birth <= Date.current

    errors.add(:date_of_birth, "can't be in the future")
  end
end
