# Duels: "дуель 300" in reply to someone,
# or "@bot дуель @нік 300", stakes 300 жмихкоїнів of each on
# rock-paper-scissors. Challenge posts the offer; the opponent accepts or
# runs; Press holds both stakes, takes the secret picks and pays the
# winner; Expiry closes one nobody answers in time and returns the stakes.
module Duels
  TIME_TO_ANSWER = 1.hour

  module_function

  # From Zhmykhcoins::NEW_RULES_FROM, or as soon as the recap has announced
  # them (Zhmykhcoins::Announcement) in a chat of the same bank; until the
  # new year they're for the old жмихкоїни.
  def on?(chat)
    Zhmykhcoins.new_rules? || Zhmykhcoins::Announcement.sent_to?(Zhmykhcoins::Bank.sharing_with(chat))
  end
end
