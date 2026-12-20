# A "що послухати" or "що переслухати" reply long enough for a Ще button:
# what it lists, so a press can render another page (Camerton::ListPages).
# Telegram keeps only 64 bytes of callback data per button, too few for a
# genre or artist query. Only requested_by (who sent the command) may turn
# its pages. A new table, so creating it and its indexes locks
# nothing big; the foreign keys briefly lock chats and users.
class CreatePagedLists < ActiveRecord::Migration[8.1]
  def change
    create_table :paged_lists do |t|
      t.references :chat, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :requested_by, null: false, foreign_key: { to_table: :users }
      t.string :list, null: false
      t.string :kind
      t.string :query
      t.integer :seed
      t.boolean :show_skips, null: false, default: false
      t.timestamps
    end
  end
end
