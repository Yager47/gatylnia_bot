# chats has a handful of rows, but this follows the safe pattern anyway: a
# nullable column with no default is metadata-only, the index is built
# concurrently, and the foreign key is validated in a separate step that
# doesn't block writes.
class AddGuessArchiveForToChats < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    # Set on a hidden chat that only holds releases and reviews for the
    # guessing game of the chat it points to (Chat#guess_archives).
    add_column :chats, :guess_archive_for_id, :bigint
    add_index :chats, :guess_archive_for_id, algorithm: :concurrently
    add_foreign_key :chats, :chats, column: :guess_archive_for_id, validate: false
    validate_foreign_key :chats, :chats, column: :guess_archive_for_id
  end
end
