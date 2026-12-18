# Builds a year recap (Camerton::YearRecapCommand) from the source chat's
# data, renders its messages and starts sending them in the target chat:
# the same chat, or the rehearsal chat. A real run (source is target) also
# stores the numbers (YearRecap). Safe to run twice: a second run finds the
# first still sending and does nothing.
class StartYearRecapJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  def perform(target, source, year)
    data = Camerton::YearRecapBuilder.new(chat: source, year: year).call
    parts = Camerton::YearRecapMessages.new(chat: source, data: data).parts

    # The chat row lock keeps two runs from starting at once.
    delivery = target.with_lock do
      next if YearRecapDelivery.sending_in?(target)

      YearRecap.record!(source, year, data) if source == target
      target.year_recap_deliveries.create!(year: year, parts: parts)
    end

    SendYearRecapPartJob.perform_later(delivery, 0) if delivery
  end
end
