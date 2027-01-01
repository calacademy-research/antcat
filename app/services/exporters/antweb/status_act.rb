# frozen_string_literal: true

# AntWeb export: the published treatment behind a name's current status, as one statement with links ("Synonym of
# Strumigenys louisianae Roger, 1863 in Brown, 1953g: 28 PDF and Smith, 1979: 1404 PDF"), which AntWeb shows as the
# status (Brian Fisher, 30 Dec 2026, D-20261230-5). It documents treatments and does not say who made an act first.
#
# Read from the structured history items, never guessed. At most two papers: the first that supports exactly the
# relationship shown and, when a line that says something else came after it, also the paper that begins the current
# uninterrupted treatment. When the items do not settle it there is no statement, and `reason` says why, so the name
# can be listed and corrected.
module Exporters
  module Antweb
    class StatusAct
      include ActionView::Helpers::OutputSafetyHelper # For `#safe_join`.
      include Service

      Result = Struct.new(:html, :reason)
      Statement = Struct.new(:lead, :supporting, :current)

      class NotClear < StandardError; end

      NOT_COVERED = 'status not covered'
      NO_LINE = 'no line'
      NO_CITATION = 'no citation'
      LATER_LINE = 'a later line says something else'
      SAME_TIME_AS_OTHER = 'same year as a line that says something else'
      SEVERAL_FIRST = 'several papers in the first year'
      NO_SUPPORT = 'only errors, provisional or implied citations'
      FREEFORM_LINE = 'freeform line about status'
      SAME_GENUS_AND_RANK = 'same genus and rank as the current name'
      OTHER_PROTONYM = 'the current name is another protonym'
      ONE_OF_TWO = 'genus and rank changed, only one of them settled' # With a phrase.
      ORDER_NOT_KNOWN = 'two statements of one year, order not known' # With a phrase.
      UNEXPECTED = 'error'

      # Freeform lines cannot be read by a program; one that is about status could change the answer.
      FREEFORM_STATUS_REGEX = /
        synonym|status\ as|subspecies\ of|combination\ in|reviv|raised\ to|replacement\ name|incertae|
        unidentifiable|nomen\ dubium|species\ inquirenda|
        \bas\ (genus|subgenus|tribe|subtribe|subfamily|family)\b
      /ix
      # What such a line may say without touching the current status; only these words are ignored, the rest of the line
      # is still checked. An unnecessary replacement name is a synonym by its nature, so that is neutral for a synonym only.
      NEUTRAL_REGEX = /
        \A\[?(second\ )?replacement\ name\ for\ \{[a-z]+\ \d+\}|
        \bno\ replacement\ name\ assigned\b
      /ix
      NEUTRAL_FOR_SYNONYM_REGEX = /
        \A\[?unnecessary\ (\((second|third|redundant)\)\ )?replacement\ name\ for\ \{[a-z]+\ \d+\}
      /ix
      FULL_DATE_REGEX = /\A(\d{4})-?(0[1-9]|1[0-2])-?(0[1-9]|[12]\d|3[01])\z/

      # Notes in brackets after the pages (`citation_note`, or in `pages` itself).
      ERROR_REGEX = /[(\[][^)\]]*\berror\b/i # Neither supports nor contradicts.
      WEAK_REGEX = /[(\[][^)\]]*(provisional|\bby implication|\bby inference|\bimplied\b)/i # Does not support.

      SYNONYM_ITEMS = [::History::Definitions::JUNIOR_SYNONYM_OF, ::History::Definitions::AS_SYNONYM_OF]
      # What contradicts a synonymy: another senior name, or a treatment as a name in use.
      AGAINST_SYNONYMY = [
        *SYNONYM_ITEMS,
        ::History::Definitions::SENIOR_SYNONYM_OF,
        ::History::Definitions::STATUS_AS_SPECIES,
        ::History::Definitions::SUBSPECIES_OF,
        ::History::Definitions::AS_GENUS,
        ::History::Definitions::AS_RANK_OF
      ]
      RANK_ITEMS = [
        ::History::Definitions::STATUS_AS_SPECIES,
        ::History::Definitions::SUBSPECIES_OF,
        ::History::Definitions::JUNIOR_SYNONYM_OF
      ]

      attr_private_initialize :taxon

      def call
        statements = statements_of_status
        return Result.new(nil, NOT_COVERED) if statements.empty?

        Result.new(format_statements(statements), @remark)
      rescue NotClear => e
        Result.new(nil, e.message)
      rescue StandardError => e
        # One odd record must not stop the nightly export: its cell is empty and the log says which record.
        Rails.logger.error "StatusAct: taxon #{taxon.id}: #{e.class}: #{e.message}"
        Result.new(nil, "#{UNEXPECTED}: #{e.class}")
      end

      private

        def statements_of_status
          case taxon.status
          when Status::SYNONYM              then [synonymy(taxon)]
          when Status::OBSOLETE_COMBINATION then statements_of_old_combination
          when Status::HOMONYM              then [replacement]
          else []
          end
        end

        # An old combination has no history of its own: it is read from the terminal taxon of the same protonym.
        def statements_of_old_combination
          case terminal_taxon.status
          when Status::SYNONYM        then [synonymy(terminal_taxon)]
          when Status::UNIDENTIFIABLE then [unidentifiable]
          when Status::VALID          then species_group? ? moves : []
          else []
          end
        end

        # The moves of subgenera, tribes and other higher names are not covered.
        def species_group?
          taxon.is_a?(SpeciesGroupTaxon) && terminal_taxon.is_a?(SpeciesGroupTaxon)
        end

        def terminal_taxon
          @_terminal_taxon ||= begin
            terminal = taxon
            seen_ids = Set[taxon.id]
            while terminal.status.in?(Status::PASS_THROUGH_NAMES) &&
                (next_taxon = terminal.current_taxon) && seen_ids.add?(next_taxon.id)
              terminal = next_taxon
            end
            raise NotClear, OTHER_PROTONYM unless terminal.protonym_id == taxon.protonym_id

            terminal
          end
        end

        def synonymy synonym
          senior_protonym_id = synonym.current_taxon.protonym_id
          raise NotClear, OTHER_PROTONYM if senior_protonym_id == synonym.protonym_id

          items = items_of(synonym, AGAINST_SYNONYMY)
          matching = items.select { |item| junior_synonym_item?(item) && senior_protonym_id_of(item) == senior_protonym_id }
          statement safe_join(['Synonym of ', with_author(synonym.current_taxon)]), matching, items - matching
        end

        def junior_synonym_item? item
          item.type == ::History::Definitions::JUNIOR_SYNONYM_OF ||
            (item.type == ::History::Definitions::AS_SYNONYM_OF && item.subtype == 'Junior')
        end

        def senior_protonym_id_of item
          item.object_protonym_id || item.object_taxon&.protonym_id
        end

        def unidentifiable
          without_genus = ::History::Definitions::UNPLACED_UNIDENTIFIABLE_TAXON
          items = items_of(terminal_taxon, [*RANK_ITEMS, ::History::Definitions::INCERTAE_SEDIS_IN, without_genus])
          matching = items.select do |item|
            item.type == without_genus ||
              item.subtype.in?([::History::Definitions::UNIDENTIFIABLE_TAXON, ::History::Definitions::UNIDENTIFIABLE_TO_GENUS])
          end
          statement 'Treated as unidentifiable', matching, items - matching
        end

        # From one genus to another, from one rank to another, or both: then two statements with one paper each, the one
        # that begins the current treatment. When only one of the two is settled, that one is given.
        def moves
          wanted = [(:combination if genus_changed?), rank_move].compact
          raise NotClear, SAME_GENUS_AND_RANK if wanted.empty?

          unsettled = nil
          statements = wanted.filter_map do |move|
            __send__(move)
          rescue NotClear => e
            unsettled ||= e
            nil
          end
          raise unsettled if statements.empty?

          @remark = ONE_OF_TWO if unsettled
          statements.size == 2 ? in_date_order(statements) : statements
        end

        def in_date_order statements
          order = compare(*statements.map(&:current))
          @remark = ORDER_NOT_KNOWN if order.nil?
          order == 1 ? statements.reverse : statements
        end

        def genus_changed?
          taxon.name.genus_epithet != terminal_taxon.name.genus_epithet
        end

        def rank_move
          return (:treated_as_species unless taxon.is_a?(Species)) if terminal_taxon.is_a?(Species)
          return unless terminal_taxon.is_a?(Subspecies)
          return if taxon.is_a?(Subspecies) && taxon.species.protonym_id == terminal_taxon.species.protonym_id

          :treated_as_subspecies
        end

        def combination
          genus = terminal_taxon.genus
          items = items_of(terminal_taxon, [::History::Definitions::COMBINATION_IN])
          matching = items.select do |item|
            item.object_taxon == genus || (item.object_taxon.is_a?(Subgenus) && item.object_taxon.genus == genus)
          end
          statement safe_join(['Placed in ', genus.name_with_fossil]), matching, items - matching
        end

        def treated_as_species
          items = items_of(terminal_taxon, RANK_ITEMS)
          matching = items.select { |item| item.type == ::History::Definitions::STATUS_AS_SPECIES }
          statement 'Treated as a species', matching, items - matching
        end

        def treated_as_subspecies
          species = terminal_taxon.species
          items = items_of(terminal_taxon, RANK_ITEMS)
          matching = items.select do |item|
            item.type == ::History::Definitions::SUBSPECIES_OF && item.object_protonym_id == species.protonym_id
          end
          statement safe_join(['Treated as a subspecies of ', with_author(species)]), matching, items - matching
        end

        def replacement
          replacement_name = taxon.homonym_replaced_by
          items = items_of(taxon, [::History::Definitions::HOMONYM_REPLACED_BY], with_reference: false)
          matching = items.select { |item| replacement_name && item.object_taxon&.protonym_id == replacement_name.protonym_id }
          raise NotClear, NO_LINE if matching.empty?

          cited = matching.select(&:reference)
          raise NotClear, NO_CITATION if cited.empty?

          statement safe_join(['Replaced by ', with_author(replacement_name)]), cited, items.select(&:reference) - cited
        end

        def items_of owner, types, with_reference: true
          all_items = history_items_of(owner)
          raise NotClear, FREEFORM_LINE if all_items.any? { |item| freeform_about_status?(item, owner) }

          items = all_items.select { |item| item.type.in?(types) }
          with_reference ? items.select(&:reference) : items
        end

        def freeform_about_status? item, owner
          return false unless item.taxt_type?

          taxt = item.taxt.gsub(NEUTRAL_REGEX, '')
          taxt = taxt.sub(NEUTRAL_FOR_SYNONYM_REGEX, '') if owner.status == Status::SYNONYM
          taxt.match?(FREEFORM_STATUS_REGEX)
        end

        def history_items_of owner
          @_history_items_of ||= {}
          @_history_items_of[owner.id] ||=
            owner.history_items_for_taxon.includes(:reference, :object_protonym, :object_taxon).to_a
        end

        def with_author name
          safe_join([name.name_with_fossil, ' ', name.author_citation])
        end

        def statement lead, matching, others
          raise NotClear, NO_LINE if matching.empty?

          others = others.reject { |item| noted?(item, ERROR_REGEX) }
          supporting = matching.reject { |item| noted?(item, ERROR_REGEX) || noted?(item, WEAK_REGEX) }
          raise NotClear, NO_SUPPORT if supporting.empty?

          Statement.new(lead, supporting, first_of(after_others(supporting, others)))
        end

        def noted? item, regex
          [item.pages, item.citation_note].any? { |text| text.to_s.match?(regex) }
        end

        # The current uninterrupted treatment: what comes after the last item that says something else.
        def after_others supporting, others
          current = supporting.reject { |item| others.any? { |other| compare(other, item) == 1 } }
          raise NotClear, LATER_LINE if current.empty?
          if current.any? { |item| others.any? { |other| compare(other, item) != -1 } }
            raise NotClear, SAME_TIME_AS_OTHER
          end

          current
        end

        def first_of items
          items.find { |item| items.all? { |other| compare(item, other).in?([-1, 0]) } } ||
            raise(NotClear, SEVERAL_FIRST)
        end

        # -1, 0 (the same paper) or 1; `nil` when the order is not known: two papers of one year without full dates,
        # or a paper without a year.
        def compare item, other
          return 0 if item.reference_id == other.reference_id

          by_year = item.reference.year <=> other.reference.year
          return by_year unless by_year&.zero?

          date = full_date(item.reference)
          other_date = full_date(other.reference)
          return if date.nil? || other_date.nil? || date == other_date

          date <=> other_date
        end

        # A date counts only when it is complete, certain and of the year the reference is cited with.
        def full_date reference
          year, month, day = FULL_DATE_REGEX.match(reference.date.to_s)&.captures
          return unless year.to_i == reference.year

          [month, day].join
        end

        def format_statements statements
          phrases = statements.map.with_index do |statement, index|
            lead = statement.lead
            lead = safe_join([lead[0].downcase, lead[1..].html_safe]) unless index.zero?
            papers = statements.one? ? [first_of(statement.supporting), statement.current].uniq(&:reference_id) : [statement.current]
            citations = papers.map { |item| AntwebFormatter::CitationLink[item.reference, item.pages] }
            safe_join([lead, ' in ', safe_join(citations, ' and ')])
          end
          safe_join(phrases, '; ')
        end
    end
  end
end
