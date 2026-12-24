# How often the members of some chats used a word this year and whom they
# called it, for the year recaps, as plain JSON:
# { "until", "days" => { date => messages }, "authors" and "pairs" => who
# wrote it and who called whom, "everyone" => said to all at once, "bot" =>
# messages of the bot's own, "stems" => { stem => messages } }.
# YearRecapWordStats reads it.
#
# `saved` is an earlier result and this only adds the messages after its
# "until", so the part of the year the bot has no messages of can be counted
# by hand and saved ahead, and a run's result is the next run's `saved`. Keys
# it doesn't know are kept. "nicknames" => { user id => [start of a name, ...] }
# in it tells whom "Петька такий-то" is about.
#
# Who is meant is a guess: whoever is named, else, in a short message or one
# that says "ти", whoever it replies to or whoever wrote just before.
#
# Two queries, whatever the number of chats and messages.
class YearRecapWord
  # What someone wrote longer ago than this isn't what's being answered.
  SOON = 5.minutes
  # A message this short is an answer even without "ти".
  FEW_WORDS = 3
  YOU = /(?<![[:alpha:]])(?:ти|тебе|тобі|тобою)(?![[:alpha:]])/i
  ALL_OF_YOU = /(?<![[:alpha:]])(?:ви|вас|вам|вами)(?![[:alpha:]])/i

  # The author of the last message of someone else's before this one.
  BEFORE_SQL = <<~SQL.squish.freeze
    (SELECT earlier.user_id FROM messages earlier
     WHERE earlier.chat_id = messages.chat_id AND earlier.role = 0 AND earlier.user_id <> messages.user_id
       AND earlier.created_at BETWEEN messages.created_at - interval '#{SOON.to_i} seconds' AND messages.created_at
     ORDER BY earlier.created_at DESC, earlier.id DESC LIMIT 1) AS before_id
  SQL

  # stems: { name => pattern }, what counts as the word. plural: its forms
  # that are never about one person. A name is itself a looser pattern, for
  # the database.
  def initialize(saved:, chats:, range:, stems:, plural: nil)
    @saved = saved.to_h
    @chats = chats
    @range = range
    @stems = stems
    @plural = plural
  end

  def to_h
    @saved.merge(
      "until" => [ from, @range.end ].compact.max.iso8601(6),
      "days" => add("days", by_members.map { |message| message.created_at.in_time_zone.to_date.iso8601 }),
      "stems" => add("stems", by_members.flat_map { |message| stems_in(message) }),
      "authors" => rows("authors", %w[user_id], by_members.map { |message| [ message.user_id ] }),
      "pairs" => rows("pairs", %w[from to], by_members.filter_map { |message| pair(message) }),
      "everyone" => @saved["everyone"].to_i + by_members.count { |message| to_everyone?(message) },
      "bot" => @saved["bot"].to_i + messages.count(&:assistant?)
    )
  end

  private

  def from
    @from ||= Time.iso8601(@saved["until"]) if @saved["until"]
  end

  def messages
    @messages ||= begin
      scope = Message.where(chat: @chats, created_at: @range)
      scope = scope.where("messages.created_at > ?", from) if from
      scope.where("messages.content ~* ?", sql_pattern).select("messages.*", BEFORE_SQL).includes(:reply_to)
        .to_a.select { |message| stems_in(message).any? }
    end
  end

  # Only narrows down what's loaded. In a database with the C collation ~*
  # ignores the case of Latin letters only, hence the spellings.
  def sql_pattern
    @stems.keys.flat_map { |stem| [ stem, stem.capitalize, stem.upcase ] }.join("|")
  end

  def by_members
    @by_members ||= messages.select { |message| message.user? && message.user_id }
  end

  def stems_in(message)
    @stems.filter_map { |stem, pattern| stem if pattern.match?(message.content) }
  end

  def to_everyone?(message)
    message.content.match?(ALL_OF_YOU) || (@plural && message.content.match?(@plural))
  end

  def pair(message)
    return if to_everyone?(message)

    to = named(message) || (answered(message) if message.content.split.size <= FEW_WORDS || message.content.match?(YOU))
    [ message.user_id, to ] if to && to != message.user_id
  end

  def named(message)
    ids = nicknames.filter_map { |user_id, pattern| user_id if user_id != message.user_id && message.content.match?(pattern) }
    ids.first if ids.one?
  end

  def nicknames
    @nicknames ||= @saved["nicknames"].to_h.to_h { |user_id, starts| [ user_id.to_i, /(?<![[:alpha:]])(?:#{Regexp.union(starts).source})/i ] }
  end

  # Nobody when it answers the bot or someone the bot doesn't know.
  def answered(message)
    return message.reply_to.user_id if message.reply_to
    return quoted(message.reply_snapshot) if message.reply_snapshot

    message.before_id
  end

  # Older snapshots have only the name Telegram showed; two members with the
  # same one can't be told apart.
  def quoted(snapshot)
    known =
      if snapshot["user_telegram_id"]
        members.select { |user| user.telegram_id == snapshot["user_telegram_id"] }
      else
        members.select { |user| [ user.first_name, user.last_name ].compact.join(" ").presence == snapshot["user_name"] }
      end
    known.first.id if known.one?
  end

  def members
    @members ||= User.where(id: ChatUser.where(chat: @chats).select(:user_id)).to_a
  end

  def add(key, values)
    @saved[key].to_h.merge(values.tally) { |_value, before, now| before + now }
  end

  # [{ ...names, "total" }, ...], the most first.
  def rows(key, names, values)
    before = @saved[key].to_a.to_h { |row| [ row.values_at(*names), row["total"] ] }
    before.merge(values.tally) { |_ids, one, other| one + other }
      .sort_by { |ids, total| [ -total, ids ] }.map { |ids, total| { **names.zip(ids).to_h, "total" => total } }
  end
end
