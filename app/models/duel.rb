# Rock-paper-scissors between two members for a stake each (see Duels).
class Duel < ApplicationRecord
  # Pick => the pick it beats.
  BEATS = { "rock" => "scissors", "paper" => "rock", "scissors" => "paper" }.freeze

  belongs_to :chat
  belongs_to :challenger, class_name: "User"
  belongs_to :opponent, class_name: "User"
  belongs_to :winner, class_name: "User", optional: true

  # offered: waits for the opponent. playing: both stakes are held, waits
  # for picks. The rest are over; a cancelled one couldn't be paid for.
  enum :status, { offered: 0, playing: 1, finished: 2, declined: 3, expired: 4, cancelled: 5 }

  validates :stake, :round, numericality: { only_integer: true, greater_than: 0 }
  validates :challenger_pick, :opponent_pick, inclusion: { in: BEATS.keys }, allow_nil: true

  def players
    [ challenger, opponent ]
  end

  def live?
    offered? || playing?
  end

  def overdue?
    live? && expires_at <= Time.current
  end

  def pick_of(player)
    player == challenger ? challenger_pick : opponent_pick
  end

  def loser
    (players - [ winner ]).first if winner
  end
end
