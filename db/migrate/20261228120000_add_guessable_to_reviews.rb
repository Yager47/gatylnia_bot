# reviews is small (about 1k rows), and a nullable column with no default is
# metadata-only: a brief lock, no table rewrite, no backfill in the migration
# (see rake camerton:mark_guessable).
class AddGuessableToReviews < ActiveRecord::Migration[8.1]
  def change
    # Whether the replies make a round of "вгадай реліз" even when they say
    # nothing about how the music sounds. Null: never asked.
    add_column :reviews, :guessable, :boolean
  end
end
