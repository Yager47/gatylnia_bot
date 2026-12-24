# Plumbing shared by the per-mode message handlers (see MessageHandler).
# Building one does no database work; subclasses implement #handle.
class ChatModeHandler
  def initialize(message:, chat:)
    @message = message
    @chat = chat
  end

  def call
    user # every message makes its sender a chat member, answered or not
    handle
  end

  private

  def handle
    raise NotImplementedError
  end

  # Finds or creates the sender and their membership in the chat.
  def user
    @user ||= ChatMembers::Resolver.new(chat: @chat, from: @message[:from]).call
  end

  def record_message(content: nil)
    MessageRecorder.new(chat: @chat, telegram_message: @message, user: user, role: :user, content: content).record
  end

  # Kept as "Петро записав відео 10s."; what's said in it comes later, if at
  # all (HandleVideoNoteJob).
  def record_video_note
    record_message(content: Video::NoteAnalyzer.build_description(user, @message[:video_note][:duration], nil))
  end

  # outcome: a String, a Response::Threaded to answer a given message, a
  # Response::Html, or a Response::Batch of those, each its own message.
  def deliver(outcome)
    Response::Delivery.new(chat: @chat).call(outcome)
  end
end
