# A member's skip of a release in one chat: it leaves their "що послухати"
# and their daily reminders. Five a month (ReleaseSkip::MONTHLY_LIMIT),
# counted by created_at. A new table, so creating it and its indexes locks
# nothing big; the foreign keys briefly lock chats, users and releases.
class CreateReleaseSkips < ActiveRecord::Migration[8.1]
  def change
    create_table :release_skips do |t|
      t.references :chat, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.references :release, null: false, foreign_key: true
      t.timestamps
    end
    # Also serves the monthly count: chat_id and user_id lead it.
    add_index :release_skips, [ :chat_id, :user_id, :release_id ], unique: true
  end
end
