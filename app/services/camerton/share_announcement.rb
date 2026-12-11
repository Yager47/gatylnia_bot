module Camerton
  # The bot's reply to a shared link, naming the release so people see the
  # link was understood: "🎵 Queen — Bohemian Rhapsody · пісня". Discogs adds
  # the album, year and styles when it found them; a re-share adds when it was
  # first shared here and its average score. A second line links the
  # release on every platform it's known on (CrossLinker adds the others
  # after the reply is sent; update_links then edits it).
  class ShareAnnouncement
    STYLES_SHOWN = 2
    LINK_ORDER = [ Platforms::YoutubeMusic, Platforms::AppleMusic, Platforms::Spotify ].freeze

    def initialize(share)
      @share = share
      @release = share.release
    end

    # Sends once per share, and only once the release has been looked up.
    # The row lock makes a parallel job wait and then see announced_at; if the
    # send fails, the lock's transaction rolls back the assistant message.
    def deliver
      return if @release.pending?

      @share.with_lock do
        next if @share.announced_at

        chat = @share.chat
        reply = chat.messages.create!(role: :assistant, content: html)
        ChatMessenger.new(chat: chat).deliver(reply, reply_to: @share.telegram_message_id, parse_mode: "HTML", link_preview: false)
        # Replies to the announcement count as feedback too (ReviewRecorder).
        @share.update!(announced_at: Time.current, announcement_telegram_message_id: reply.telegram_message_id)
      end
    end

    # Edits the sent reply when the release's links changed since. The
    # stored text changes only once Telegram has the new one, so a retry
    # after a failed edit tries again.
    def update_links
      return unless @share.announced_at && @share.announcement_telegram_message_id

      chat = @share.chat
      reply = chat.messages.find_by(role: :assistant, telegram_message_id: @share.announcement_telegram_message_id)
      current = html
      return if reply.nil? || reply.content == current

      reply.content = current
      ChatMessenger.new(chat: chat).edit(reply, parse_mode: "HTML", link_preview: false)
      reply.save!
    end

    # The whole reply, as Telegram HTML.
    def html
      [ ERB::Util.html_escape(text), links_line ].compact.join("\n")
    end

    # The first line, as plain text.
    def text
      text =
        if @release.resolved?
          [ Formatting.release(@release), Formatting.kind(@release), *discogs_details ].join(" · ")
        else
          "#{Formatting::ICONS.fetch(@release.kind)} #{Formatting.kind(@release).capitalize}: назву на #{Links.platform(@release.platform)::LABEL} не знайшов, але відгуки приймаю."
        end

      [ text, history ].compact.join(" · ")
    end

    private

    # "YouTube Music · Apple Music · Spotify", each a link: the release's own
    # link on its platform, else the oldest link merged into it. Nil while
    # the release has no name.
    def links_line
      return unless @release.resolved?

      by_platform = [ @release, *Release.where(merged_into_id: @release.id).order(:id) ]
        .group_by(&:platform).transform_values(&:first)

      LINK_ORDER.filter_map do |platform|
        release = by_platform[platform::NAME]
        %(<a href="#{ERB::Util.html_escape(release.url)}">#{platform::LABEL}</a>) if release
      end.join(" · ")
    end

    # "A Night At The Opera, 1975", "Hard Rock, Art Rock": the album and year
    # (an album's own year), then two styles, or genres when it has none.
    def discogs_details
      origin = [ @release.album_title, @release.year ].compact.join(", ")
      sound = (@release.styles.presence || @release.genres.presence)&.first(STYLES_SHOWN)&.join(", ")

      [ origin, sound ].compact_blank
    end

    # Nil for the first share in this chat. The average counts every review
    # here, the sharers' own included.
    def history
      chat_shares = ReleaseShare.where(chat_id: @share.chat_id, release_id: @release.id)
      first_shared_at = chat_shares.where(shared_at: ...@share.shared_at).minimum(:shared_at)
      return unless first_shared_at

      average = Review.where(chat_id: @share.chat_id, release_id: @release.id)
        .where.not(score: nil)
        .average(:score)

      "вже скидали #{first_shared_at.strftime(date_format(first_shared_at))}, " +
        (average ? "середня #{Formatting.score(average)}" : "оцінок ще нема")
    end

    def date_format(time)
      time.year == @share.shared_at.year ? "%d.%m" : "%d.%m.%Y"
    end
  end
end
