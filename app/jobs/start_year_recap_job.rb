# Builds a year recap (YearRecapCommand) from the source chat's data, renders
# its messages and starts sending them in the target chat: the same chat, or
# the rehearsal chat. A real run (source is target) also stores the numbers
# (YearRecap). Safe to run twice: a second run finds the first still sending
# and does nothing, without paying for the AI again.
class StartYearRecapJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  # kind: "camerton" or "gatylnia" (YearRecapCommand::KINDS).
  def perform(target, source, year, kind)
    return if YearRecapDelivery.sending_in?(target)

    data, parts = kind == "gatylnia" ? gatylnia(source, year) : camerton(source, year)

    # The chat row lock keeps two runs from starting at once.
    delivery = target.with_lock do
      next if YearRecapDelivery.sending_in?(target)

      YearRecap.record!(source, year, data) if source == target
      target.year_recap_deliveries.create!(year: year, parts: parts)
    end

    SendYearRecapPartJob.perform_later(delivery, 0) if delivery
  end

  private

  # The AI writes the jokes on the members' cards.
  def camerton(chat, year)
    data = Camerton::YearRecapBuilder.new(chat: chat, year: year).call
    Camerton::YearRecapAi.new(chat: chat).add(data)
    [ data, Camerton::YearRecapMessages.new(chat: chat, data: data).parts ]
  end

  # YEAR_RECAP_POINTS_CHAT_ID (a Telegram chat id): another chat of the same
  # people, whose жмихкоїни count too.
  def gatylnia(chat, year)
    others = Chat.where(telegram_id: ENV["YEAR_RECAP_POINTS_CHAT_ID"].presence).where.not(id: chat.id).to_a
    data = Gatylnia::YearRecapBuilder.new(chat: chat, year: year, points_chats: [ chat, *others ]).call
    Gatylnia::YearRecapAi.new(chat: chat).add(data)
    [ data, Gatylnia::YearRecapMessages.new(chat: chat, data: data).parts ]
  end
end
