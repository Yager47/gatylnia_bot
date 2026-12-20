module Response
  # Sends an outcome (a String, Threaded, Html or Batch; see Response) to a
  # chat, each part as its own message, and keeps each in the chat history
  # as an assistant message. HTML replies are lists ("що послухати", help),
  # so a preview of their first link would only get in the way.
  class Delivery
    def initialize(chat:)
      @chat = chat
    end

    def call(outcome)
      return outcome.outcomes.each { |part| call(part) } if outcome.is_a?(Batch)

      text, reply_to, parse_mode, markup =
        case outcome
        when Threaded then [ outcome.text, outcome.reply_to, nil, nil ]
        when Html then [ outcome.text, nil, "HTML", outcome.markup ]
        else [ outcome, nil, nil, nil ]
        end
      reply = @chat.messages.create!(role: :assistant, content: text)
      ChatMessenger.new(chat: @chat).deliver(reply, reply_to: reply_to, parse_mode: parse_mode, link_preview: parse_mode.nil?, reply_markup: markup)
    end
  end
end
