# A chat's Camerton recap of a calendar year, frozen once built so later
# replays ("підсумки року 2026") show what was posted. A new table, so
# creating it and its index locks nothing big; the foreign key briefly
# locks chats.
class CreateYearRecaps < ActiveRecord::Migration[8.1]
  def change
    create_table :year_recaps do |t|
      t.references :chat, null: false, foreign_key: true, index: false
      t.integer :year, null: false
      t.jsonb :data, null: false
      t.timestamps
    end
    add_index :year_recaps, [ :chat_id, :year ], unique: true
  end
end
