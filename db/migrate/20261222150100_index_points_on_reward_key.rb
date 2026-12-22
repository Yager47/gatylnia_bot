# Built CONCURRENTLY so writes to points aren't blocked; that can't run
# inside a transaction. If the build fails it leaves an INVALID index
# behind: drop it before re-running, since if_not_exists would skip it.
class IndexPointsOnRewardKey < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :points, [ :chat_id, :user_id, :reward_key ], unique: true, where: "reward_key IS NOT NULL",
      algorithm: :concurrently, if_not_exists: true
  end
end
