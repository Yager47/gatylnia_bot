# Loads Faraday, whose errors are retried below (ChatMessenger sends through it).
require "telegram/bot"

# Sends one message of a year recap run (YearRecapDelivery), text, an image
# card or a forwarded message, then queues the next one GAP later, so the
# recap unfolds over a few minutes.
class SendYearRecapPartJob < ApplicationJob
  GAP = 25.seconds
  # Before a part marked "quick": there's little to read in the one before.
  QUICK_GAP = GAP / 2
  # A forwarded message comes right after its caption.
  FORWARD_GAP = 2.seconds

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

    self.class.set(wait: gap_before(delivery.parts[index + 1])).perform_later(delivery, index + 1) if sent && !delivery.finished?
  end

  private

  def send_part(chat, part)
    return send_card(chat, part["card"]) if part["card"]
    return send_forward(chat, part["forward"]) if part["forward"]

    reply = chat.messages.create!(role: :assistant, content: part.fetch("text"))
    ChatMessenger.new(chat: chat).deliver(reply, parse_mode: "HTML", link_preview: false)
  end

  def gap_before(part)
    return FORWARD_GAP if part&.key?("forward")

    part&.key?("quick") ? QUICK_GAP : GAP
  end

  # A message Telegram won't forward (deleted, say) is quoted instead, so
  # the recap goes on.
  def send_forward(chat, forward)
    messenger = ChatMessenger.new(chat: chat)
    reply = chat.messages.create!(role: :assistant, content: "↪️ #{forward['text'].presence || 'Переслане повідомлення'}")
    messenger.forward(reply, from_chat_id: forward["chat_id"], message_id: forward["message_id"])
  rescue Telegram::Bot::Exceptions::ResponseError => e
    raise unless e.error_code == 400

    Rails.logger.warn("[SendYearRecapPartJob] Message #{forward['message_id']} not forwarded: #{e.message}")
    reply.update!(content: forward["text"].present? ? "«#{forward['text']}»" : forward["gone"])
    messenger.deliver(reply, link_preview: false)
  end

  # A card ImageMagick can't draw is left out: the text card after it says
  # the same, and the recap goes on.
  def send_card(chat, card)
    Dir.mktmpdir("year-recap-card") do |dir|
      avatar = Camerton::MemberAvatar.download(card["telegram_id"], dir: dir)
      path = File.join(dir, "card.png")
      drawer = card["recap"] == "gatylnia" ? Gatylnia::YearRecapCard : Camerton::YearRecapCard
      drawer.new(card, avatar: avatar).write(path)
      reply = chat.messages.create!(role: :assistant, content: "🖼 Картка року: #{card['name']}")
      ChatMessenger.new(chat: chat).deliver_photo(reply, path)
    end
  rescue MiniMagick::Error => e
    Rails.logger.warn("[SendYearRecapPartJob] Card for #{card['name']} not drawn: #{e.class}: #{e.message.to_s.scrub}")
  end
end
