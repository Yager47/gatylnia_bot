# A member's skip of a release in a chat (Camerton::ReleaseSkipper): it
# leaves their "що послухати" and daily reminders for good.
class ReleaseSkip < ApplicationRecord
  MONTHLY_LIMIT = 5

  belongs_to :chat
  belongs_to :user
  belongs_to :release

  validates :release_id, uniqueness: { scope: [ :chat_id, :user_id ] }

  # Skips made in the calendar month of `now`, in the app's time zone (Kyiv):
  # unused ones don't carry over.
  scope :in_month_of, ->(now) { where(created_at: now.all_month) }
end
