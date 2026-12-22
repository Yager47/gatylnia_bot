module Gatylnia
  # The жмихкоїни members gave or took by replying with a number
  # (Response::Reply), with the message each was for. A Point doesn't store
  # that message, and older ones not even the giver, so both come from the
  # reply itself: a recorded message like "+200", saved just before its
  # Point. Points without such a reply (rewards, RPS, purchases) are left out.
  #
  # Two queries for the points and the replies plus one for the replied-to
  # messages, whatever the number of chats.
  class PointGifts
    # message_id: the Telegram id of the replied-to message; nil for replies
    # from before the bot saved what they replied to (May 2026).
    Gift = Data.define(:point_id, :chat_id, :giver_id, :receiver_id, :amount, :at, :message_id, :text)

    NUMBER = /\A\s*[+-]?\d+\s*\z/
    # The same in Postgres, whose \s and \d match these messages alike.
    NUMBER_SQL = '^\s*[+-]?\d+\s*$'.freeze
    # A Point is created in the same transaction as its reply's Message.
    MAX_DELAY = 5.seconds

    def initialize(chats:, range:)
      @chats = chats
      @range = range
    end

    def all
      @all ||= begin
        unused = replies.group_by(&:chat_id)
        points.filter_map do |point|
          reply = unused.fetch(point.chat_id, []).select { |candidate| match?(candidate, point) }.max_by(&:created_at)
          next unless reply

          unused[point.chat_id].delete(reply)
          gift(point, reply)
        end
      end
    end

    private

    def points
      Point.where(chat: @chats, created_at: @range, activity_id: nil, reward_key: nil).order(:created_at, :id)
    end

    def replies
      Message.user.where(chat: @chats, created_at: (@range.begin - MAX_DELAY)..@range.end)
        .where("messages.content ~ ?", NUMBER_SQL).includes(:reply_to).select { |message| NUMBER.match?(message.content) }
    end

    # The daily budget can make a Point smaller than the number asked for, and
    # came together with giver_id: a Point without one has the exact number.
    # Otherwise an RPS loss could pass for someone's "-100" sent just then.
    def match?(reply, point)
      return false unless reply.created_at.between?(point.created_at - MAX_DELAY, point.created_at)
      return false if reply.user_id == point.user_id
      return false if point.giver_id && point.giver_id != reply.user_id
      return false if reply.reply_to&.user_id && reply.reply_to.user_id != point.user_id

      asked = Integer(reply.content.strip, 10)
      return asked == point.amount unless point.giver_id

      asked.positive? == point.amount.positive? && asked.abs >= point.amount.abs
    end

    def gift(point, reply)
      snapshot = reply.reply_snapshot || {}
      Gift.new(
        point_id: point.id, chat_id: point.chat_id, giver_id: reply.user_id, receiver_id: point.user_id,
        amount: point.amount, at: point.created_at,
        message_id: reply.reply_to&.telegram_message_id || snapshot["telegram_message_id"],
        text: reply.reply_to&.content || snapshot["content"] || point.reason
      )
    end
  end
end
