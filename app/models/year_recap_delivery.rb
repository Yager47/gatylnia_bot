# One run of the year recap in a chat (Camerton::YearRecapCommand): its
# messages as Telegram HTML ([{ "text" => ... }, ...]), rendered once, and
# how many SendYearRecapPartJob has sent so far.
class YearRecapDelivery < ApplicationRecord
  # A run that hasn't moved for this long is taken as stuck (its job lost),
  # so it no longer holds up a new one.
  STUCK_AFTER = 15.minutes

  belongs_to :chat

  validates :year, numericality: { only_integer: true }
  validates :parts, presence: true

  # Whether a run in the chat still has messages to send.
  def self.sending_in?(chat, now: Time.current)
    where(chat: chat).where("sent_count < jsonb_array_length(parts)").where(updated_at: (now - STUCK_AFTER)..).exists?
  end

  def finished?
    sent_count >= parts.size
  end
end
