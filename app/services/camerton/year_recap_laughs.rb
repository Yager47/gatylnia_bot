module Camerton
  # What the chat laughed at the most, for the year recap: its messages and
  # the short videos (Instagram Reels, YouTube Shorts) shared in it, found by
  # Gatylnia::Laughter.
  #
  # REPOSTER, another bot, answers a social link with the video itself.
  # Laughs at that copy count for whoever sent the link, and the copy is what
  # the recap forwards: the originals get deleted.
  #
  # earlier: rows of the same shape, found in a chat export for the part of
  # the year the bot has no messages of ({ "funniest" => [...], "clips" =>
  # [...] }). A message in them may have a "telegram_chat_id", the chat it can
  # be forwarded from, or no "telegram_message_id" at all: then it's quoted.
  #
  # Five queries on top of Laughter's however much was shared.
  class YearRecapLaughs
    LIMIT = 5
    CLIP = %r{instagram\.com/(?:[\w.]+/)?reels?/|youtube\.com/shorts/}i
    # A laugh at any of these is at what's behind the link, not at the message.
    # YouTube Music is music, not a video.
    SOCIAL = %r{(?:instagram|tiktok|facebook|(?<!music\.)youtube)\.com/|youtu\.be/}i
    REPOSTER = "TikArchive".freeze
    # The copy comes seconds after the link, so at most this many messages
    # later.
    COPY_WITHIN = 3

    def initialize(chat:, range:, earlier: nil)
      @chat = chat
      # Before the chat became a supergroup its messages were numbered
      # differently (PreSupergroupMessageIds) and can't be forwarded.
      @range = [ range.begin, chat.supergroup_since ].compact.max..range.end
      @earlier = earlier || {}
    end

    # The funniest first.
    def to_h
      {
        "funniest" => Gatylnia::Laughter.best(rows.select { |row| funny?(row) } + @earlier.fetch("funniest", []), LIMIT),
        "clips" => Gatylnia::Laughter.best(clips + @earlier.fetch("clips", []), LIMIT)
      }
    end

    private

    def rows
      @rows ||= Gatylnia::Laughter.new(chats: [ @chat ], range: @range, reposted: SOCIAL).rows
    end

    # Text and video messages: photos, voice messages and stickers are left
    # out.
    def funny?(row)
      !social?(row) && row["messages"].all? { |message| message["media"] ? message["media"] == "video_note" : message["text"].present? }
    end

    def social?(row)
      copy?(row) || row["messages"].any? { |message| SOCIAL.match?(message["text"]) }
    end

    def copy?(row)
      row["user_id"].nil? && row["author_name"].to_s.start_with?(REPOSTER)
    end

    # A row per video with the laughs at its link and at its copy together.
    # One whose copy can't be told is left out: there's nothing to forward.
    def clips
      by_link = rows.select { |row| social?(row) }.group_by { |row| link_of(row) }.except(nil)
      by_link.filter_map do |link, own|
        copy_id = own.find { |row| copy?(row) }&.then { |row| id_of(row) } || likely_copy_id(link)
        laughs = laughs_at(link, own)
        next if copy_id.nil? || laughs.empty?

        {
          "chat_id" => @chat.id, "at" => link.created_at.iso8601, "user_id" => link.user_id, "author_name" => nil,
          "messages" => [ { "telegram_message_id" => copy_id, "text" => nil } ],
          "letters" => laughs.sum { |laugh| laugh["text"].length }, "laughs" => laughs
        }
      end
    end

    # Everyone's longest laugh at the link or the copy, never the sender's own.
    def laughs_at(link, rows)
      rows.flat_map { |row| row["laughs"] }.reject { |laugh| laugh["user_id"] == link.user_id }
        .group_by { |laugh| laugh["user_id"] }.map { |_user_id, own| own.max_by { |laugh| laugh["text"].length } }
        .sort_by { |laugh| [ -laugh["text"].length, laugh["user_id"] ] }
    end

    # The message with the video's link, or nil when there's none (a link of
    # another kind, say).
    def link_of(row)
      ids = copy?(row) ? (1..COPY_WITHIN).map { |back| id_of(row) - back } : row["messages"].pluck("telegram_message_id").reverse
      link = ids.filter_map { |id| social_messages[id] }.first
      link if link && CLIP.match?(link.content)
    end

    # The first message after the link that the bot has no record of: bots
    # don't see each other's.
    def likely_copy_id(link)
      ((link.telegram_message_id + 1)..(link.telegram_message_id + COPY_WITHIN)).find { |id| recorded_ids.exclude?(id) }
    end

    def id_of(row) = row["messages"].last["telegram_message_id"]

    # Every link a row may be about, by Telegram id.
    def social_messages
      @social_messages ||= begin
        ids = rows.select { |row| social?(row) }.flat_map { |row| ((id_of(row) - COPY_WITHIN)..id_of(row)).to_a }.uniq
        @chat.messages.user.where(telegram_message_id: ids).select { |message| SOCIAL.match?(message.content) }.index_by(&:telegram_message_id)
      end
    end

    def recorded_ids
      @recorded_ids ||= begin
        ids = social_messages.keys.flat_map { |id| ((id + 1)..(id + COPY_WITHIN)).to_a }
        @chat.messages.where(telegram_message_id: ids).pluck(:telegram_message_id).to_set
      end
    end
  end
end
