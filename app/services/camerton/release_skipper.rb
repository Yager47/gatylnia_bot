module Camerton
  # "@bot пропусти" (or пропускаю, скіпаю, скіп, пропуск, skip) in reply to a
  # shared release or its announcement: the release leaves the member's
  # "що послухати" and daily reminders for good. Five skips per member per
  # chat per calendar month (Kyiv); unused ones don't carry over. A release
  # the member owns (ReleaseOwners), has scored or has already skipped
  # can't be skipped and costs nothing. A release only in a ratings import
  # has no share to reply to: re-share it, then skip that share. The release
  # menu's Пропусти (ReleaseMenu) passes the share itself.
  class ReleaseSkipper
    NOT_A_REPLY = "Відповідай цією командою на посилання з релізом або на мою відповідь під ним.".freeze

    def initialize(chat:, user:, reply_to_message: nil, share: nil, now: Time.current)
      @chat = chat
      @user = user
      @reply_to_message = reply_to_message
      @share = share
      @now = now
    end

    # Plain text for the reply.
    def call
      share = @share || RepliedShare.find(chat: @chat, reply_to_message: @reply_to_message, replied_at: @now)
      return NOT_A_REPLY unless share

      release = share.release
      name = Formatting.release(release)

      # The member's row lock makes a parallel or repeated skip wait, then
      # count the first one: never more than the limit.
      @chat.chat_users.find_or_create_by!(user: @user).with_lock do
        refusal(release, name) || skip(release, name)
      end
    end

    # The number of skips the member has left this month.
    def self.left(chat:, user:, now: Time.current)
      ReleaseSkip::MONTHLY_LIMIT - ReleaseSkip.where(chat: chat, user: user).in_month_of(now).count
    end

    private

    def refusal(release, name)
      if ReleaseOwners.user_id(@chat, release) == @user.id
        "#{name} — твій реліз, його нема в твоєму списку."
      elsif Review.where(chat: @chat, user: @user, release: release).where.not(score: nil).exists?
        "#{name} уже має твою оцінку, його нема в твоєму списку."
      elsif ReleaseSkip.exists?(chat: @chat, user: @user, release: release)
        "#{name} уже пропущено."
      elsif left.zero?
        "Пропуски на цей місяць закінчились (#{ReleaseSkip::MONTHLY_LIMIT} з #{ReleaseSkip::MONTHLY_LIMIT}), нові будуть 1 числа."
      end
    end

    def skip(release, name)
      ReleaseSkip.create!(chat: @chat, user: @user, release: release, created_at: @now, updated_at: @now)
      "⏭ Пропустив #{name}. Лишилось пропусків цього місяця: #{left}/#{ReleaseSkip::MONTHLY_LIMIT}."
    end

    def left
      self.class.left(chat: @chat, user: @user, now: @now)
    end
  end
end
