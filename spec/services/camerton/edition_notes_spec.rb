require "rails_helper"

RSpec.describe Camerton::EditionNotes do
  describe ".strip" do
    it "drops edition notes at the end, in any bracket style, keeping the case" do
      {
        "Revolver (Remastered 2009)" => "Revolver",
        "Revolver (2009 Remaster)" => "Revolver",
        "Revolver [Remastered]" => "Revolver",
        "Revolver - Remastered 2009" => "Revolver",
        "Let It Be (2021 Mix)" => "Let It Be",
        "Abbey Road (2019 Remix) (Remastered)" => "Abbey Road",
        "Tago Mago (Digitally Remastered Version)" => "Tago Mago",
        "Ahmed's Blues (2020 Digitally Remastered)" => "Ahmed's Blues",
        "Blessed State (2006 Remastered Version)" => "Blessed State",
        "Exciter (Deluxe)" => "Exciter",
        "Abbey Road (Super Deluxe Edition)" => "Abbey Road",
        "L.A. Woman (50th Anniversary Deluxe Edition)" => "L.A. Woman",
        "Rated R - Deluxe Edition" => "Rated R",
        "Rubber Soul (2009 Deluxe Version)" => "Rubber Soul",
        "Penny Lane (Single Version)" => "Penny Lane",
        "Drowning (Album Version)" => "Drowning",
        "Enjoy the Silence (Radio Edit)" => "Enjoy the Silence",
        "Strobe (Original Mix)" => "Strobe",
        "Lonely Woman (Mono)" => "Lonely Woman",
        "My Generation (Stereo Version)" => "My Generation",
        "Hey Jude (Stereo Version) [Remastered 2015]" => "Hey Jude",
        "Stan (Explicit)" => "Stan",
        "Blue Monday - 1988 Version" => "Blue Monday",
        "Something (Version 2019)" => "Something"
      }.each { |title, stripped| expect(described_class.strip(title)).to eq(stripped), title }
    end

    it "drops remaster variants, explicit, non-LP, regional and monophonic versions" do
      {
        "Inner Urge (Remastered 2004/Rudy Van Gelder Edition)" => "Inner Urge",
        "Infant Eyes (Remastered1998/Rudy Van Gelder Edition)" => "Infant Eyes",
        "Mahjong (Rudy Van Gelder 24 Bit Mastering/1999 Digital Remaster)" => "Mahjong",
        "Tres Hombres (Expanded 2006 Remaster)" => "Tres Hombres",
        "Unknown Pleasures (2019 Digital Master)" => "Unknown Pleasures",
        "Black Cloud (Explicit Album Version)" => "Black Cloud",
        "Born To Hula (Non-LP Version)" => "Born To Hula",
        "The Who Sings My Generation (U.S. Version)" => "The Who Sings My Generation",
        "How Does It Feel to Feel (US Version)" => "How Does It Feel to Feel",
        "Missouri Kids Cuss ('98 Version)" => "Missouri Kids Cuss",
        "A Love Supreme, Pt. I - Acknowledgement (Monophonic Mix)" => "A Love Supreme, Pt. I - Acknowledgement",
        "A Love Supreme (Monophonic Edition)" => "A Love Supreme"
      }.each { |title, stripped| expect(described_class.strip(title)).to eq(stripped), title }
    end

    it "keeps notes that mark another recording or a bigger album" do
      [
        "Yesterday (Live Version)", "Creep (Acoustic Version)", "Children (Dream Version)",
        "Isn't It a Pity (Demo Version)", "Naima (Alternate Take)", "Junk (Esher Demo)",
        "Let It Be (Some DJ Mix)", "I'm Designer (Hot Chip Remix)", "Skream! (Expanded Edition)",
        "Lifelines (feat. Nya)", "Grotesque (After the Gramme)", "The Beatles (White Album)",
        "Penetration [2023 Remaster] (Bowie Mix)", "BONE THRONE [2017]", "Move Bitch (1973)",
        "Finger of Death (2004 Cut)", "Out To Lunch (Remastered 1998/Live Edition)"
      ].each { |title| expect(described_class.strip(title)).to eq(title) }
    end

    it "keeps a title that is nothing but a note, and trims spaces" do
      expect(described_class.strip("(Remastered)")).to eq("(Remastered)")
      expect(described_class.strip("Deluxe")).to eq("Deluxe")
      expect(described_class.strip("Version")).to eq("Version")
      expect(described_class.strip(" Mood (Remaster) ")).to eq("Mood")
      expect(described_class.strip(nil)).to eq("")
    end
  end
end
