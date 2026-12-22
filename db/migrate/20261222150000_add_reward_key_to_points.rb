# What a reward was for ("review-12", "achievement-40"), so it's paid once
# and can be taken back. Nullable without a default: no table rewrite.
class AddRewardKeyToPoints < ActiveRecord::Migration[8.1]
  def change
    add_column :points, :reward_key, :string
  end
end
