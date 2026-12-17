# A chat's Camerton recap of one calendar year (Camerton::YearRecapBuilder),
# stored as built so a replay shows the same numbers even after more
# reviews come in.
class YearRecap < ApplicationRecord
  belongs_to :chat

  validates :year, numericality: { only_integer: true }
  validates :data, presence: true

  # The chat's recap of the year: the stored one, or a new one built as of
  # now and stored. Safe when two jobs capture the same year at once: the
  # unique index keeps one, and both get it.
  def self.capture!(chat, year, now: Time.current)
    find_by(chat: chat, year: year) ||
      create_or_find_by!(chat: chat, year: year) do |recap|
        recap.data = Camerton::YearRecapBuilder.new(chat: chat, year: year, now: now).call
      end
  end
end
