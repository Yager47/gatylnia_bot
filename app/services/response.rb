# Responders decide whether and how the bot answers a message. Each #call
# returns one of:
#   a String - reply with it; no later responder runs
#   Threaded - the same, sent as a reply to a given Telegram message
#   Html     - the same, as Telegram HTML (links, mentions)
#   Batch    - several of the above, sent one after another
#   STOP     - don't reply, and no later responder runs either
#   nil      - not mine; let the next responder try
module Response
  STOP = :stop

  # text, answering the Telegram message with id reply_to.
  Threaded = Data.define(:text, :reply_to)

  # text in Telegram HTML; the responder escapes everything that isn't markup.
  # markup: inline buttons under it (Telegram::Bot::Types::InlineKeyboardMarkup), if any.
  Html = Data.define(:text, :markup) do
    def initialize(text:, markup: nil)
      super
    end
  end

  # outcomes: Strings, Threaded or Html, each sent as its own message, in order.
  Batch = Data.define(:outcomes)

  # Whether an outcome is something to send (see ChatModeHandler#deliver).
  def self.answer?(outcome)
    outcome.is_a?(String) || outcome.is_a?(Threaded) || outcome.is_a?(Html) || outcome.is_a?(Batch)
  end

  # Calls the responders (lambdas, so later ones aren't even built) in order
  # and returns the first non-nil outcome, or nil if none answered.
  def self.first(responders)
    responders.each do |responder|
      outcome = responder.call
      return outcome unless outcome.nil?
    end

    nil
  end
end
