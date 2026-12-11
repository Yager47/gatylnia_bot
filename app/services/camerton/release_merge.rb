module Camerton
  # Two links to the same song or album (another upload of it, a lyric
  # video) are one release. Once a release is resolved, it merges into the
  # oldest other release of the same kind, artist and title (ignoring case
  # and surrounding spaces): its shares, reviews and skips move there, and it stays
  # behind only to map its link (merged_into). Edition notes don't count
  # (EditionNotes): "Revolver (Remastered 2009)" and "Penny Lane (Single
  # Version)" match "Revolver" and "Penny Lane", while "(Some DJ Mix)" or
  # "(Live Version)" stays a release of its own.
  #
  # A member who reviewed both keeps one review: the messages are joined and
  # the review is re-scored from all of them, silently.
  class ReleaseMerge
    # The title without edition notes (EditionNotes), for comparing.
    def self.base_title(title)
      EditionNotes.strip(title).downcase
    end

    # into: the release to merge into, whatever the names (CrossLinker knows
    # two links are one release); by default the oldest of the same name.
    def initialize(release, into: nil)
      @release = release
      @into = into
    end

    # The release this one would merge into, or nil.
    def target
      return if @release.merged_into_id
      return (@into unless @into == @release) if @into
      return unless @release.resolved? && @release.artist.present? && @release.title.present?

      # Same artist in SQL, then the titles here: an artist has few releases.
      title = self.class.base_title(@release.title)
      Release.where(kind: @release.kind, status: :resolved, merged_into_id: nil)
        .where.not(id: @release.id)
        .where("LOWER(TRIM(artist)) = ?", normalized(@release.artist))
        .order(:id)
        .find { |release| self.class.base_title(release.title) == title }
    end

    # Returns the release merged into, or nil when there was nothing to merge.
    def call
      to_rescore = []

      merged_into = Release.transaction do
        # Two duplicates resolving at once would each see the other as the
        # target; one at a time per name, they merge one way.
        lock_name
        @release.reload
        next unless (found = target)

        @release.shares.update_all(release_id: found.id, updated_at: Time.current)
        # Links already merged into this release: one step, never a chain.
        Release.where(merged_into_id: @release.id).update_all(merged_into_id: found.id, updated_at: Time.current)
        to_rescore = move_reviews(found)
        move_skips(found)
        @release.update!(merged_into: found)
        found
      end

      to_rescore.each { |review| ScoreReviewJob.perform_later(review, react: false) }
      # A member who reviewed both now has one review instead of two.
      Chat.where(id: to_rescore.map(&:chat_id).uniq).each { |chat| CheckAchievementsJob.perform_later(chat) }
      merged_into
    end

    private

    # Returns the reviews that gained messages and need a new score.
    def move_reviews(found)
      @release.reviews.to_a.filter_map do |review|
        kept = Review.find_by(chat_id: review.chat_id, user_id: review.user_id, release: found)
        if kept
          review.messages.update_all(review_id: kept.id, updated_at: Time.current)
          review.destroy!
          kept
        else
          review.update!(release: found)
          nil
        end
      end
    end

    # A member who skipped this release has skipped the one it merges into;
    # one skip each, so a duplicate goes.
    def move_skips(found)
      kept = found.skips.select(:chat_id, :user_id)
      @release.skips.where("(chat_id, user_id) IN (#{kept.to_sql})").delete_all
      @release.skips.update_all(release_id: found.id, updated_at: Time.current)
    end

    def lock_name
      key = [ "camerton_release", @release.kind, normalized(@release.artist), self.class.base_title(@release.title) ].join(":")
      Release.connection.execute(Release.sanitize_sql_array([ "SELECT pg_advisory_xact_lock(hashtext(?))", key ]))
    end

    def normalized(name)
      name.to_s.strip.downcase
    end
  end
end
