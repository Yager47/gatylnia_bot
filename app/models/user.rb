class User < ApplicationRecord
  has_many :chat_users, dependent: :destroy
  has_many :chats, through: :chat_users
  has_many :entries, dependent: :destroy
  has_many :activities, dependent: :destroy
  has_many :points, dependent: :destroy
  has_many :given_points, class_name: "Point", foreign_key: :giver_id, inverse_of: :giver, dependent: :nullify
  has_many :messages, dependent: :destroy
  has_many :release_shares, dependent: :destroy
  has_many :reviews, dependent: :destroy
  has_many :release_skips, dependent: :destroy
  has_many :paged_lists, dependent: :destroy
  has_many :requested_paged_lists, class_name: "PagedList", foreign_key: :requested_by_id, dependent: :destroy, inverse_of: :requested_by
  has_many :guess_games, dependent: :destroy
  has_many :offered_duels, class_name: "Duel", foreign_key: :challenger_id, inverse_of: :challenger, dependent: :destroy
  has_many :received_duels, class_name: "Duel", foreign_key: :opponent_id, inverse_of: :opponent, dependent: :destroy
  has_many :audio_tracks, dependent: :destroy
  has_many :track_notes, dependent: :destroy
  has_many :achievements, dependent: :destroy

  validates :telegram_id, presence: true

  # Leaves out the accounts in IGNORED_USER_IDS (Telegram user ids, separated
  # by commas): people who aren't really in the group. Chat#users goes by it;
  # the year recap counts them all the same.
  scope :not_ignored, -> { where.not(telegram_id: ENV["IGNORED_USER_IDS"].to_s.split(",").map(&:strip)) }

  def name
    [ first_name, last_name ].compact.join(" ")
  end
end
