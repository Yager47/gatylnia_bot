# One round of "вгадай альбом" (Camerton::GuessAlbum): whose game it is,
# the review shown (with names hidden), the six albums on the buttons and
# what the player picked. Answered rounds are the player's tally. A new
# table, so creating it and its indexes locks nothing big; the foreign keys
# briefly lock chats, users, reviews and releases.
class CreateGuessGames < ActiveRecord::Migration[8.1]
  def change
    create_table :guess_games do |t|
      t.references :chat, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      # Nil once the review is deleted or merged away; the round still counts.
      t.references :review, foreign_key: true
      t.references :release, null: false, foreign_key: true
      t.bigint :option_release_ids, array: true, null: false
      t.text :review_text, null: false
      t.references :chosen_release, foreign_key: { to_table: :releases }, index: false
      t.boolean :correct
      t.datetime :answered_at
      t.timestamps
    end

    add_index :guess_games, [ :chat_id, :user_id ]
  end
end
