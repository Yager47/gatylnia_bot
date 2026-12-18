# Loads Faraday, whose errors are retried below (ChatMessenger sends through it).
require "telegram/bot"

# Sends one message of a year recap run (YearRecapDelivery), then queues the
# next one GAP later, so the recap unfolds over a few minutes.
class SendYearRecapPartJob < ApplicationJob
  GAP = 25.seconds

  queue_as :default

  retry_on Faraday::ConnectionFailed, Faraday::TimeoutError, wait: :polynomially_longer, attempts: 3

  discard_on ActiveJob::DeserializationError

  # Safe to run twice: the row lock and sent_count let only the job for the
  # next message send it. If sending fails, the count rolls back with the
  # assistant message, so a retry sends it again.
  def perform(delivery, index)
    sent = delivery.with_lock do
      next false unless delivery.sent_count == index && !delivery.finished?

      reply = delivery.chat.messages.create!(role: :assistant, content: delivery.parts[index].fetch("text"))
      ChatMessenger.new(chat: delivery.chat).deliver(reply, parse_mode: "HTML", link_preview: false)
      delivery.update!(sent_count: index + 1)
    end

    self.class.set(wait: GAP).perform_later(delivery, index + 1) if sent && !delivery.finished?
  end
end
