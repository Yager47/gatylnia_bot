# Loads Faraday, whose errors are retried below (ChatMessenger sends through it).
require "telegram/bot"

# Sends one message of a year recap run (YearRecapDelivery), text or an
# image card, then queues the next one GAP later, so the recap unfolds over
# a few minutes.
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

      send_part(delivery.chat, delivery.parts[index])
      delivery.update!(sent_count: index + 1)
    end

    self.class.set(wait: GAP).perform_later(delivery, index + 1) if sent && !delivery.finished?
  end

  private

  def send_part(chat, part)
    return send_card(chat, part["card"]) if part["card"]

    reply = chat.messages.create!(role: :assistant, content: part.fetch("text"))
    ChatMessenger.new(chat: chat).deliver(reply, parse_mode: "HTML", link_preview: false)
  end

  # A card ImageMagick can't draw is left out: the text card after it says
  # the same, and the recap goes on.
  def send_card(chat, card)
    Dir.mktmpdir("year-recap-card") do |dir|
      avatar = Camerton::MemberAvatar.download(card["telegram_id"], dir: dir)
      path = File.join(dir, "card.png")
      Camerton::YearRecapCard.new(card, avatar: avatar).write(path)
      reply = chat.messages.create!(role: :assistant, content: "🖼 Картка року: #{card['name']}")
      ChatMessenger.new(chat: chat).deliver_photo(reply, path)
    end
  rescue MiniMagick::Error => e
    Rails.logger.warn("[SendYearRecapPartJob] Card for #{card['name']} not drawn: #{e.class}: #{e.message.to_s.scrub}")
  end
end
