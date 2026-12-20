module Camerton
  # Camerton's commands in chats with it on: "топ", "дно" (optionally
  # "альбоми"/"пісні", then "за тиждень/місяць/рік"), "оцінки" in reply to a
  # shared release, "[мої] оцінки [альбоми|пісні] <артист>", "артисти", "критики",
  # "суперечливі", "статистика", "камертони", "мій смак", "смак з @нік",
  # "що послухати [альбоми|пісні] [жанр або артист] [@нік]" (or "шо послухати"),
  # "що переслухати [альбоми|пісні] [жанр або артист]" (or "шо переслухати"),
  # "жанри", achievements: "ачівки" / "досягнення" and "мої ачівки" /
  # "мої досягнення", "пропусти" (SKIP) in reply to a shared release, and the
  # game "вгадай альбом" (GuessAlbum).
  class StatsCommand
    # Period word => [Time range method, label for the reply header]
    PERIODS = {
      "тиждень" => [ :all_week, "поточний тиждень" ],
      "місяць" => [ :all_month, "поточний місяць" ],
      "рік" => [ :all_year, "поточний рік" ]
    }.freeze

    KINDS = { "альбоми" => "album", "пісні" => "song" }.freeze

    SKIP = %w[пропусти пропускаю скіпаю скіп пропуск skip].freeze

    RANKING = /\A(топ|дно)(?: (#{KINDS.keys.join('|')}))?(?: за (#{PERIODS.keys.join('|')}))?\z/
    TASTE_MATCH = /\Aсмак з @(\w+)\z/
    # A lone "оцінки альбоми" is a search for an artist called "альбоми".
    ARTIST_SCORES = /\A(мої )?оцінки(?: (#{KINDS.keys.join('|')}))? (.+)\z/
    # The genre or artist is whatever is left; only the asker's own list.
    RELISTEN = /\A(?:що|шо) переслухати(?: (#{KINDS.keys.join('|')}))?(?: (.+))?\z/
    # The genre or artist is whatever is left before an optional @нік; it
    # can't hold an @, so "що послухати rock @olya ще щось" isn't ours.
    TO_LISTEN = /\A(?:що|шо) послухати(?: (#{KINDS.keys.join('|')}))?(?: ([^@]+?))?(?: @(\w+))?\z/

    def initialize(command:, chat:, user: nil, reply_to_message: nil)
      @command = command.strip
      @chat = chat
      @user = user
      @reply_to_message = reply_to_message
    end

    # Returns the reply text (a Response::Html for "що послухати", "що
    # переслухати" and "вгадай альбом", and for "[мої] оцінки [альбоми|пісні] <артист>" a
    # Response::Batch of them when the list takes more than one message), or
    # nil when the command isn't
    # Camerton's.
    # Expects the command already lowercased, without the bot mention.
    def call
      return unless @chat.camerton_enabled?

      if (match = RANKING.match(@command))
        ranking(*match.captures)
      elsif (match = TASTE_MATCH.match(@command))
        taste_match(match[1])
      elsif (match = RELISTEN.match(@command))
        relisten(*match.captures)
      elsif (match = TO_LISTEN.match(@command))
        to_listen(*match.captures)
      elsif (match = ARTIST_SCORES.match(@command))
        artist_scores(match[2], match[3].squish, mine: match[1].present?)
      else
        case @command
        when "оцінки" then release_card
        when "критики" then Critics.new(chat: @chat).text
        when "артисти" then Artists.new(chat: @chat).text
        when "суперечливі" then Controversial.new(chat: @chat).text
        when "статистика" then Stats.new(chat: @chat).text
        when "камертони" then Sharers.new(chat: @chat).text
        when "мій смак" then Taste.new(chat: @chat, user: @user).text
        when "жанри" then Genres.new(chat: @chat).text
        when "ачівки", "досягнення" then Achievements::Overview.new(chat: @chat).text
        when "мої ачівки", "мої досягнення" then Achievements::Personal.new(chat: @chat, user: @user).text
        when "вгадай альбом" then GuessAlbum.start(chat: @chat, user: @user)
        when *SKIP then ReleaseSkipper.new(chat: @chat, user: @user, reply_to_message: @reply_to_message).call
        end
      end
    end

    private

    def ranking(word, kind, period)
      range_method, label = PERIODS[period]
      range = Time.current.public_send(range_method) if range_method
      Ranking.new(chat: @chat, best: word == "топ", kind: KINDS[kind], range: range, label: label || "весь час").text
    end

    def artist_scores(kind, artist, mine:)
      scores = ArtistScores.new(chat: @chat, artist: artist, kind: KINDS[kind], user: (@user if mine))
      messages = scores.messages.map { |text| Response::Html.new(text: text) }
      messages.one? ? messages.first : Response::Batch.new(outcomes: messages)
    end

    def taste_match(username)
      other = find_member(username)
      return "Не знайшов @#{username} у цьому чаті." unless other
      return "Із собою збіг завжди 100%." if other == @user

      TasteMatch.new(chat: @chat, user: @user, other: other).text
    end

    def relisten(kind, query)
      ListPages.start(PagedList.new(chat: @chat, user: @user, requested_by: @user, list: "relisten", kind: KINDS[kind], query: query&.squish, seed: ListPages.new_seed))
    end

    def to_listen(kind, query, username)
      member = username ? find_member(username) : @user
      return "Не знайшов @#{username} у цьому чаті." unless member

      ListPages.start(PagedList.new(chat: @chat, user: member, requested_by: @user, list: "to_listen", kind: KINDS[kind], query: query&.strip, show_skips: member == @user))
    end

    # Usernames are case-insensitive in Telegram; the command is lowercased.
    def find_member(username)
      @chat.users.find_by("LOWER(users.username) = ?", username)
    end

    def release_card
      share = RepliedShare.find(chat: @chat, reply_to_message: @reply_to_message)
      return "Відповідай цією командою на посилання з релізом або на мою відповідь під ним." unless share

      ReleaseCard.new(share).text
    end
  end
end
