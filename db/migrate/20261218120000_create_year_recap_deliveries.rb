# One run of "@bot підсумки року" in a chat: its messages, rendered once,
# and how many have been sent. SendYearRecapPartJob sends them one at a
# time. A new table, so creating it and its index locks nothing big; the
# foreign key briefly locks chats.
class CreateYearRecapDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :year_recap_deliveries do |t|
      t.references :chat, null: false, foreign_key: true
      t.integer :year, null: false
      t.jsonb :parts, null: false
      t.integer :sent_count, null: false, default: 0
      t.timestamps
    end
  end
end
