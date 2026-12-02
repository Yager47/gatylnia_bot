module Camerton
  # Trailing title notes that only mark another edition or cut of the same
  # recording: a remaster, a dated remix, a deluxe edition, a single, radio,
  # album, mono or regional version. "Revolver (Remastered 2009)" and
  # "Penny Lane (Single Version)" are "Revolver" and "Penny Lane"; "(Some DJ
  # Mix)", "(Live Version)", "(Demo)" or "(Expanded Edition)" is another
  # recording or a bigger album and stays.
  module EditionNotes
    # A trailing "(…)", "[…]" or " - …" note on a title. A dash note holds no
    # brackets, so "Pt. I - Acknowledgement (Mono)" ends in "(Mono)".
    TITLE_NOTE = /\s*(?:\((?<note>[^()]*)\)|\[(?<note>[^\[\]]*)\]|\s-\s(?<note>[^-()\[\]]+))\z/
    # One edition mark. A note may join several with "/":
    # "Remastered 2004/Rudy Van Gelder Edition".
    EDITION = /\A(?:
      (?:\d{4}\s+)?(?:digital(?:ly)?\s+)?remaster(?:ed)?(?:\s*\d{4})?(?:\s+(?:version|edition))? # Remastered 2009, 2009 Remaster, Remastered1998
      | expanded\s+\d{4}\s+remaster(?:ed)?                                                        # Expanded 2006 Remaster
      | (?:\d{4}\s+)?digital\s+master                                                             # 2019 Digital Master
      | rudy\s+van\s+gelder(?:\s+edition|\s+24\s+bit\s+mastering)                                 # Rudy Van Gelder Edition
      | \d{4}\s+(?:re-?)?mix                                                                      # 2021 Mix, 2021 Remix
      | (?:\d{4}\s+|\d+(?:st|nd|rd|th)\s+anniversary\s+)?(?:super\s+)?deluxe(?:\s+(?:edition|version))? # Deluxe, 50th Anniversary Super Deluxe Edition
      | (?:(?:explicit|clean)\s+)?(?:album|single|radio|original|mono(?:phonic)?|stereo|explicit|clean|non-lp|u\.?s\.?)
        (?:\s+(?:version|edit|mix|edition))?                                                      # Single Version, Explicit Album Version, Monophonic Edition, U.S. Version
      | (?:(?:\d{4}|'\d{2})\s+version|version\s+\d{4})                                            # 2011 Version, '98 Version, Version 2011
    )\z/xi

    module_function

    # The title without its trailing edition notes, in its own case. A title
    # that is nothing but a note keeps it.
    def strip(title)
      title = title.to_s.strip
      while (match = TITLE_NOTE.match(title)) && match.pre_match.present? && edition?(match[:note])
        title = match.pre_match.strip
      end
      title
    end

    def edition?(note)
      note.split("/").all? { |part| EDITION.match?(part.strip) }
    end
  end
end
