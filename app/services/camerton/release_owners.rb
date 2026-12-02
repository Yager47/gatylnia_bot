module Camerton
  # Who a release in a chat belongs to: whoever brought it to the chat
  # first. That's the earliest of its first share and its first score from a
  # ratings import (RatingsImport), so a member who imported a release owns
  # it even if someone shares it later. A re-share never makes a release the
  # re-sharer's, so re-sharing doesn't take it off their "що послухати" or
  # out of their daily reminders. On a tie, the share wins.
  module ReleaseOwners
    # The ids of releases the member owns, as a subquery.
    def self.release_ids(chat, user)
      owners(chat).where("release_owners.user_id = ?", user.id).select("release_owners.release_id")
    end

    # Set of [release_id, owner's user_id] for the given releases: one query.
    def self.pairs(chat, release_ids)
      owners(chat).where("release_owners.release_id IN (?)", release_ids).pluck("release_owners.release_id", "release_owners.user_id").to_set
    end

    # The owner's user id, or nil for a release nobody brought to the chat.
    def self.user_id(chat, release)
      owners(chat).where("release_owners.release_id = ?", release.id).pick("release_owners.user_id")
    end

    # A row per release (release_id, user_id). ReleaseShare only carries the
    # query: the rows aren't shares.
    def self.owners(chat)
      shares = chat.release_shares
        .select(:release_id, :user_id, "release_shares.shared_at AS arrived_at", "0 AS priority", :id)
      imports = Review.spreadsheet.where(chat: chat).where.not(score: nil).where.not(scored_at: nil)
        .select(:release_id, :user_id, "reviews.scored_at AS arrived_at", "1 AS priority", :id)
      arrivals = Arel.sql("(#{shares.to_sql} UNION ALL #{imports.to_sql}) AS arrivals")
      first_arrivals = ReleaseShare.unscoped.from(arrivals)
        .select("DISTINCT ON (arrivals.release_id) arrivals.release_id, arrivals.user_id")
        .order(Arel.sql("arrivals.release_id, arrivals.arrived_at, arrivals.priority, arrivals.id"))

      ReleaseShare.unscoped.from(first_arrivals, :release_owners)
    end
    private_class_method :owners
  end
end
