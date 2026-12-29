module Camerton
  # Adds releases and reviews from another chat to a chat's "вгадай реліз"
  # (GuessRelease) and nowhere else. They go into a hidden chat of its own
  # (Chat#guess_archives): no members, Camerton off, a telegram_id that isn't
  # Telegram's. Stats, lists, reminders, achievements and жмихкоїни read one
  # chat's own rows, so they never see these; sharing such a release in the
  # real chat makes a new share there, without the archive's reviews.
  #
  # entries are picked and approved beforehand, one Hash per release:
  #   { "url", "artist", "title",
  #     "shares" => [{ "id", "user", "at" }],
  #     "reviews" => [{ "user", "score", "summary",
  #                     "messages" => [{ "id", "share", "at", "text" }] }] }
  # user is a Telegram id of someone in the chat, id a message id in the
  # other chat, share the id of the share the message answers.
  #
  # Releases the bot already has, by link or by name (ReleaseMerge), are
  # skipped with their reviews. Silent: no messages, jobs or AI calls. Safe
  # to run again. A dry run rolls everything back.
  class GuessArchiveImport
    Report = Data.define(:releases, :reviews, :skipped)

    def initialize(chat:, entries:, dry_run: true)
      raise ArgumentError, "#{chat.title} is itself an archive" if chat.guess_archive_for_id

      @chat = chat
      @entries = entries
      @dry_run = dry_run
      @skipped = Hash.new { |hash, key| hash[key] = [] }
    end

    def call
      report = nil
      # requires_new: see HistoryImport#call.
      ActiveRecord::Base.transaction(requires_new: true) do
        report = import
        raise ActiveRecord::Rollback if @dry_run
      end
      report
    end

    private

    # Counts what the archive gained, so a second run reports zeros.
    def import
      before = counts
      @entries.each { |entry| import_entry(entry) }
      releases, reviews = counts.zip(before).map { |now, was| now - was }
      Report.new(releases: releases, reviews: reviews, skipped: @skipped.transform_values(&:dup))
    end

    def counts
      [ ReleaseShare.where(chat: archive).distinct.count(:release_id), Review.where(chat: archive).count ]
    end

    def import_entry(entry)
      link = Links.first_in({ text: entry["url"] })
      return skip(:invalid_links, entry) unless link
      return skip(:unknown_users, entry) unless senders(entry).all? { |id| users.key?(id) }

      release = release_for(link, entry) or return skip(:already_in_the_bot, entry)
      shares = entry["shares"].to_h { |share| [ share["id"], import_share(release, share) ] }
      entry["reviews"].each { |review| import_review(release, shares, review) }
    end

    # Nil when the bot has it from anywhere but this archive.
    def release_for(link, entry)
      new_release = Release.new(
        platform: link.platform, external_id: link.external_id, kind: link.kind, url: link.url,
        status: :resolved, artist: entry["artist"], title: entry["title"]
      )
      existing = Release.find_for(link) || ReleaseMerge.new(new_release).target
      return new_release.tap(&:save!) unless existing

      existing if ReleaseShare.exists?(chat: archive, release: existing)
    end

    def import_share(release, share)
      ReleaseShare.find_or_create_by!(chat: archive, telegram_message_id: share["id"]) do |new_share|
        new_share.release = release
        new_share.user = users.fetch(share["user"])
        new_share.shared_at = Time.zone.parse(share["at"])
      end
    end

    def import_review(release, shares, attributes)
      messages = attributes["messages"]
      review = Review.find_or_create_by!(chat: archive, release: release, user: users.fetch(attributes["user"])) do |new_review|
        new_review.score = attributes["score"]
        new_review.summary = attributes["summary"]
        new_review.guessable = true
        # When it was written, not now, in case the archive ever joins the chat.
        new_review.scored_at = messages.map { |message| Time.zone.parse(message["at"]) }.max
      end

      messages.each do |message|
        ReviewMessage.find_or_create_by!(release_share: shares.fetch(message["share"]), telegram_message_id: message["id"]) do |new_message|
          new_message.review = review
          new_message.source = :text
          new_message.text = message["text"]
          new_message.sent_at = Time.zone.parse(message["at"])
        end
      end
    end

    # Quiet, so the weekly жмихкоїни summary skips it too.
    def archive
      @archive ||= Chat.find_or_create_by!(telegram_id: "guess-archive:#{@chat.id}") do |archive|
        archive.guess_archive_for = @chat
        archive.telegram_type = "archive"
        archive.title = "#{@chat.title}: архів вгадайки"
        archive.mode = :quiet
      end
    end

    def senders(entry)
      (entry["shares"] + entry["reviews"]).pluck("user").uniq
    end

    # The chat's members by Telegram id.
    def users
      @users ||= @chat.users.index_by(&:telegram_id)
    end

    # "Artist — Title" by reason.
    def skip(reason, entry)
      @skipped[reason] << "#{entry['artist']} — #{entry['title']}"
      nil
    end
  end
end
