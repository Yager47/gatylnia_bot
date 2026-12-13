module Video
  class NoteTranscriber
    MODEL = "gpt-4o-mini-transcribe".freeze
    LANGUAGE = "uk".freeze

    # With the default JSON response format the result is an
    # OpenAI::Audio::Transcription, which always has #text.
    def self.call(file_path)
      File.open(file_path) do |file|
        upload = OpenAI::FilePart.new(file, filename: upload_name(file_path))
        OpenAiClient.build.audio.transcriptions.create(model: MODEL, file: upload, language: LANGUAGE).text
      end
    end

    # The model reads the Ogg Opus bytes of a Telegram voice note but rejects
    # the .oga name Telegram gives them ("Unsupported file format oga").
    def self.upload_name(file_path)
      File.basename(file_path).sub(/\.oga\z/i, ".ogg")
    end
    private_class_method :upload_name
  end
end
