module Gatylnia
  # The messages members laughed at the most, for the year recap, found in
  # the chat history: nothing else is recorded for it. A laugh ("ахахах",
  # "пхахаха", "haha") counts for the message it replies to. One that isn't a
  # reply counts for the message right before it, or for what that one
  # laughed at; if the message in between wasn't recorded (a photo, say),
  # it's left out rather than given to the wrong one. When that message ends
  # a run of its author's ("я лох", "яка там погода?"), the funny one is
  # whichever someone else's laugh replies to, or else the whole run counts
  # as one.
  #
  # Three queries plus one for the authors known only by name, whatever the
  # number of chats.
  class Laughter
    # A member's best laugh at one message.
    Laugh = Data.define(:user_id, :text) do
      def length = text.length
    end

    WORD = /[[:alpha:]]+/
    LETTERS = /\A[пвбахіїиеaxhei]+\z/i
    # At least "ахах" or "хаха".
    LAUGH = /(?:[аіїиеaei]+[хxh]+){2}|(?:[хxh]+[аіїиеaei]+){2}/i
    # Only narrows down what's loaded; the two above decide.
    LAUGH_SQL = "([аіїиеaei]+[хxh]+){2}|([хxh]+[аіїиеaei]+){2}".freeze
    # A laugh that isn't a reply, longer after the message than this, is
    # about something else.
    SOON = 5.minutes
    # A run: up to this many messages of one author, this close together.
    RUN = 3
    RUN_GAP = 1.minute
    # Messages of a chat this close together are one conversation.
    CONVERSATION = 15.minutes

    # The laughing words of a message as one: "АХАХА ну ти дав ахах" =>
    # "ахахаахах", or nil.
    def self.in(text)
      text.to_s.scan(WORD).select { |word| LETTERS.match?(word) && LAUGH.match?(word) }.join.downcase.presence
    end

    # The funniest rows first: how many laughed decides, then how long their
    # laughs are together, then the earlier one. Only the funniest of each conversation, so one
    # scene doesn't take several places.
    def self.best(rows, limit)
      ranked = rows.sort_by { |row| [ -row["laughs"].size, -row["letters"], row["at"], row["chat_id"], row["messages"].last["telegram_message_id"].to_i ] }
      ranked.each_with_object([]) do |row, best|
        break best if best.size == limit

        best << row if best.none? { |better| same_conversation?(row, better) }
      end
    end

    def self.same_conversation?(row, other)
      row["chat_id"] == other["chat_id"] && (Time.iso8601(row["at"]) - Time.iso8601(other["at"])).abs <= CONVERSATION
    end
    private_class_method :same_conversation?

    # reposted: a pattern of messages another bot answers with a message of
    # its own (a video link, say). Bots don't see each other's messages, so
    # a laugh right after that answer counts for the message before it.
    def initialize(chats:, range:, reposted: nil)
      @chats = chats
      @range = range
      @reposted = reposted
    end

    # The day of the first laugh counted, or nil.
    def since
      messages.map(&:created_at).min&.in_time_zone&.to_date&.iso8601
    end

    # The best rows as plain JSON, without "at".
    def top(limit)
      self.class.best(rows, limit).map { |row| row.except("at") }
    end

    # Everything laughed at, as plain JSON. "messages" has more than one for
    # a run, oldest first. user_id is nil when the bot doesn't know the
    # author. "at" is when it was sent, or first laughed at if it wasn't
    # recorded; "media" (MessageRecorder::MEDIA) is there only then, and only
    # if it was one.
    def rows
      messages.filter_map { |message| [ target(message), message ] if target(message) }
        .group_by { |target, _message| target.key }
        .filter_map do |_key, pairs|
          target = pairs.first.first
          laughs = laughs_at(target, pairs.map(&:last))
          next if target.bot || laughs.empty?

          media = target.media ? { "media" => target.media } : {}
          {
            "chat_id" => target.chat_id, "at" => target.at.iso8601, "user_id" => target.author, "author_name" => target.author_name,
            "messages" => target.messages.map { |id, text| { "telegram_message_id" => id, "text" => text, **media } },
            "letters" => laughs.sum(&:length),
            "laughs" => laughs.map { |laugh| { "user_id" => laugh.user_id, "text" => laugh.text } }
          }
        end
    end

    private

    # What was laughed at. at: when it was sent, or first laughed at if it
    # wasn't recorded. messages: [[Telegram id, text], ...], oldest
    # first. author: a User id, or nil. media: see #rows.
    Target = Data.define(:chat_id, :at, :messages, :author, :author_name, :bot, :media) do
      def key = [ chat_id, messages.last.first ]
    end

    # Everyone's longest, the longest first; never the author's own.
    def laughs_at(target, messages)
      messages.reject { |message| message.user_id == target.author }
        .map { |message| Laugh.new(user_id: message.user_id, text: self.class.in(message.content)) }
        .group_by(&:user_id).map { |_user_id, own| own.max_by(&:length) }
        .sort_by { |laugh| [ -laugh.length, laugh.user_id ] }
    end

    # Laughs, oldest first, so what an earlier one is about is known.
    def messages
      @messages ||= Message.user.where(chat: @chats, created_at: @range).where.not(user_id: nil).where.not(telegram_message_id: nil)
        .where("messages.content ~* ?", LAUGH_SQL).includes(:reply_to).order(:telegram_message_id)
        .select { |message| self.class.in(message.content) }
    end

    def target(message)
      @targets ||= {}
      key = key_of(message)
      return @targets[key] if @targets.key?(key)

      @targets[key] =
        if message.reply_to then through(message.reply_to)
        elsif message.reply_snapshot.present? then unrecorded(message)
        elsif (previous = previous_to(message)) then through(previous, run: true)
        end
    end

    # A message that is nothing but a laugh stands for what it laughed at.
    # run: message is only a guess, so the ones before it may be meant too.
    def through(message, run: false)
      return target(laughs_by_key[key_of(message)]) if laughs_by_key.key?(key_of(message)) && only_laugh?(message)

      meant = run ? funny_in(run_up_to(message)) : [ message ]
      Target.new(chat_id: message.chat_id, at: message.created_at, messages: meant.map { |one| [ one.telegram_message_id, one.content ] }, author: message.user_id,
        author_name: nil, bot: message.assistant?, media: nil)
    end

    def funny_in(run)
      replied = run.reverse.find { |message| replied_keys.include?(key_of(message)) }
      replied ? [ replied ] : run
    end

    # What laughs reply to, leaving out authors laughing at themselves.
    def replied_keys
      @replied_keys ||= messages.filter_map { |laugh| key_of(laugh.reply_to) if laugh.reply_to && laugh.reply_to.user_id != laugh.user_id }.to_set
    end

    # message and its author's right before it, oldest first.
    def run_up_to(message)
      run = [ message ]
      while run.size < RUN && (earlier = before_laughs[[ message.chat_id, run.first.telegram_message_id - 1 ]])
        break if earlier.user_id != message.user_id || run.first.created_at - earlier.created_at > RUN_GAP || laughs_by_key.key?(key_of(earlier))

        run.unshift(earlier)
      end
      run
    end

    def only_laugh?(message)
      message.content.scan(WORD).join.length == self.class.in(message.content).length
    end

    def unrecorded(message)
      snapshot = message.reply_snapshot
      Target.new(chat_id: message.chat_id, at: message.created_at, messages: [ [ snapshot["telegram_message_id"], snapshot["content"] ] ], author: author_of(snapshot),
        author_name: snapshot["user_name"], bot: false, media: snapshot["media"])
    end

    # Older snapshots have only the name Telegram showed; two members with
    # the same one are left unknown.
    def author_of(snapshot)
      members.find { |user| user.telegram_id == snapshot["user_telegram_id"].to_s }&.id ||
        members.select { |user| [ user.first_name, user.last_name ].compact.join(" ").presence == snapshot["user_name"] }
          .then { |same| same.first.id if same.one? }
    end

    def members
      @members ||= User.joins(:chat_users).where(chat_users: { chat: @chats }).distinct.to_a
    end

    # Telegram numbers a supergroup's messages one by one, so a missing
    # number means a message the bot didn't record.
    def previous_to(message)
      previous = before_laughs[[ message.chat_id, message.telegram_message_id - 1 ]] || reposted_before(message)
      return if previous.nil? || message.created_at - previous.created_at > SOON

      previous unless previous.user_id == message.user_id
    end

    def reposted_before(message)
      previous = before_laughs[[ message.chat_id, message.telegram_message_id - 2 ]]
      previous if previous && @reposted&.match?(previous.content)
    end

    def before_laughs
      @before_laughs ||= begin
        alone = messages.select { |message| message.reply_to.nil? && message.reply_snapshot.blank? }
        alone.group_by(&:chat_id)
          .map { |chat_id, own| Message.where(chat_id: chat_id, telegram_message_id: own.flat_map { |message| (1..RUN).map { |back| message.telegram_message_id - back } }.uniq) }
          .reduce(Message.none, :or).index_by { |message| key_of(message) }
      end
    end

    def laughs_by_key
      @laughs_by_key ||= messages.index_by { |message| key_of(message) }
    end

    def key_of(message)
      [ message.chat_id, message.telegram_message_id ]
    end
  end
end
