# Rock-paper-scissors between two members for жмихкоїни (Duels). A new
# table, so creating it and its indexes locks nothing big; the foreign keys
# briefly lock chats and users.
class CreateDuels < ActiveRecord::Migration[8.1]
  def change
    create_table :duels do |t|
      t.references :chat, null: false, foreign_key: true
      t.references :challenger, null: false, foreign_key: { to_table: :users }
      t.references :opponent, null: false, foreign_key: { to_table: :users }
      t.integer :stake, null: false
      t.integer :status, null: false
      t.integer :round, null: false
      t.string :challenger_pick
      t.string :opponent_pick
      # Nil until someone wins.
      t.references :winner, foreign_key: { to_table: :users }, index: false
      t.datetime :expires_at, null: false
      # The bot's message with the buttons; nil until it's sent.
      t.bigint :telegram_message_id
      t.timestamps
    end
  end
end
