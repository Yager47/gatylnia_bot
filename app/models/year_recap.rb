# The numbers behind the latest year recap posted in a chat
# (Camerton:: or Gatylnia::YearRecapBuilder), one row per chat and year.
# Every run of "@bot підсумки року …" builds them afresh and replaces the row,
# keeping only what was prepared ahead (Camerton::YearRecapBuilder::PREPARED).
class YearRecap < ApplicationRecord
  belongs_to :chat

  validates :year, numericality: { only_integer: true }
  validates :data, presence: true

  # Stores data as the chat's recap of the year, replacing an earlier one.
  def self.record!(chat, year, data)
    upsert({ chat_id: chat.id, year: year, data: data }, unique_by: [ :chat_id, :year ])
  end
end
