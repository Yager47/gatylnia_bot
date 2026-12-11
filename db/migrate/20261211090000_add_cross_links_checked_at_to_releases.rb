# When Camerton::CrossLinker last looked for a release on the other
# platforms; nil until it has, or when a service was down. Nullable with no
# default and no index: a metadata-only change that rewrites no rows.
class AddCrossLinksCheckedAtToReleases < ActiveRecord::Migration[8.1]
  def change
    add_column :releases, :cross_links_checked_at, :datetime
  end
end
