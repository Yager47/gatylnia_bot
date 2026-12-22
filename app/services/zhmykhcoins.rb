# The chat's points go by "жмихкоїни" in replies. They're stored as plain
# integers in Point#amount; this only names them.
module Zhmykhcoins
  # When the new rules start: see Bank and Transfer. The old ones (each chat
  # apart, 500 a day to give) can be deleted after that.
  NEW_RULES_FROM = Time.find_zone!("Europe/Kyiv").local(2027, 1, 1)

  module_function

  def new_rules?
    Time.current >= NEW_RULES_FROM
  end

  # 1 => "1 жмихкоїн", 3 => "3 жмихкоїни", 5 or 11 => "5 жмихкоїнів".
  # signed: true writes gains as "+50".
  def count(amount, signed: false)
    number = signed ? format("%+d", amount) : amount.to_s
    "#{number} #{Plural.word(amount, 'жмихкоїн', 'жмихкоїни', 'жмихкоїнів')}"
  end

  def balance(user, chat)
    Bank.new(chat).balance(user)
  end

  # Takes fee from the user's balance in chat as a Point, or returns nil when
  # the balance doesn't cover it: purchases never go below zero.
  def spend(user, chat, fee, reason:)
    Bank.new(chat).spend(user, fee, reason: reason)
  end

  def affordable?(user, chat, fee)
    balance(user, chat) >= fee
  end

  # The refusal when the balance doesn't cover a purchase.
  def not_enough(user, chat, fee)
    "Це коштує #{count(fee)}, а в тебе #{count(balance(user, chat))}. Спершу назбирай."
  end
end
