# frozen_string_literal: true

# AntWeb export: the taxonomic act behind a name's current status, as one short phrase with links ("Synonymized by
# Heterick & Shattuck, 2011: 40 PDF"), so AntWeb can show it beside the status (Brian Fisher, 30 Dec 2026).
#
# Read from the structured history items, never guessed. A line often lists several papers, and some names were
# synonymized, revived and synonymized again: the act is the earliest citation after the last item that says something
# else. When the items do not settle it there is no phrase, and `reason` says why, so the name can be listed and
# corrected.
module Exporters
  module Antweb
    class StatusAct
      include ActionView::Helpers::OutputSafetyHelper # For `#safe_join`.
      include Service

      Result = Struct.new(:html, :reason)
      Act = Struct.new(:lead, :item)

      class NotClear < StandardError; end

      NOT_COVERED = 'status not covered'
      NO_LINE = 'no line'
      NO_CITATION = 'no citation'
      LATER_LINE = 'a later line says something else'
      SAME_TIME_AS_OTHER = 'same year as a line that says something else'
      SEVERAL_FIRST = 'several papers in the first year'
      CITATION_NOTE = 'the citation has a note'
      FREEFORM_LINE = 'freeform line about status'
      SAME_GENUS_AND_RANK = 'same genus and rank as the current name'
      OTHER_PROTONYM = 'the current name is another protonym'
      OTHER_GENUS = 'line for another genus'
      ONE_OF_TWO = 'genus and rank changed, line for only one of them' # With a phrase.
      ORDER_NOT_KNOWN = 'two acts of one year, order not known' # With a phrase.
      UNEXPECTED = 'error'

      # Freeform lines cannot be read by a program; one that is about status could change the answer.
      FREEFORM_STATUS_REGEX = /synonym|status as|subspecies of|combination in|reviv|raised to|replacement name|incertae/i
      FULL_DATE_REGEX = /\A(\d{4})-?(\d{2})-?(\d{2})\z/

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
        acts = acts_behind_status
        return Result.new(nil, NOT_COVERED) if acts.empty?

        Result.new(format_acts(acts), @remark)
      rescue NotClear => e
        Result.new(nil, e.message)
      rescue StandardError => e
        # One odd record must not stop the nightly export: its cell is empty and the log says which record.
        Rails.logger.error "StatusAct: taxon #{taxon.id}: #{e.class}: #{e.message}"
        Result.new(nil, "#{UNEXPECTED}: #{e.class}")
      end

      private

        def acts_behind_status
          case taxon.status
          when Status::SYNONYM              then [synonymy(taxon)]
          when Status::OBSOLETE_COMBINATION then acts_behind_old_combination
          when Status::HOMONYM              then [replacement]
          else []
          end
        end

        # An old combination has no history of its own: it is read from the terminal taxon of the same protonym.
        def acts_behind_old_combination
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
          Act.new('Synonymized by', first_after_others(matching, items - matching))
        end

        def junior_synonym_item? item
          item.type == ::History::Definitions::JUNIOR_SYNONYM_OF ||
            (item.type == ::History::Definitions::AS_SYNONYM_OF && item.subtype == 'Junior')
        end

        def senior_protonym_id_of item
          item.object_protonym_id || item.object_taxon&.protonym_id
        end

        def unidentifiable
          items = items_of(terminal_taxon, [*RANK_ITEMS, ::History::Definitions::INCERTAE_SEDIS_IN])
          matching = items.select do |item|
            item.subtype.in?([::History::Definitions::UNIDENTIFIABLE_TAXON, ::History::Definitions::UNIDENTIFIABLE_TO_GENUS])
          end
          item = first_after_others(matching, items - matching)
          raise NotClear, OTHER_GENUS unless item.object_taxon && item.object_taxon == terminal_taxon.genus

          Act.new(safe_join(['Unidentifiable, incertae sedis in ', item.object_taxon.name_with_fossil, ':']), item)
        end

        # From one genus to another, from one rank to another, or both. When only one of two acts has a line, that one
        # is given; when a line exists but does not settle the act, nothing is.
        def moves
          wanted = [(:combination if genus_changed?), rank_move].compact
          raise NotClear, SAME_GENUS_AND_RANK if wanted.empty?

          acts = wanted.filter_map do |move|
            __send__(move)
          rescue NotClear => e
            raise unless e.message == NO_LINE

            nil
          end
          raise NotClear, NO_LINE if acts.empty?

          @remark = ONE_OF_TWO if acts.size < wanted.size
          acts.size == 2 ? in_date_order(acts) : acts
        end

        def in_date_order acts
          order = compare(acts.first.item, acts.second.item)
          @remark = ORDER_NOT_KNOWN if order.nil?
          order == 1 ? acts.reverse : acts
        end

        def genus_changed?
          taxon.name.genus_epithet != terminal_taxon.name.genus_epithet
        end

        def rank_move
          return (:raised_to_species unless taxon.is_a?(Species)) if terminal_taxon.is_a?(Species)
          return unless terminal_taxon.is_a?(Subspecies)
          return if taxon.is_a?(Subspecies) && taxon.species.protonym_id == terminal_taxon.species.protonym_id

          :made_subspecies
        end

        def combination
          genus = terminal_taxon.genus
          items = items_of(terminal_taxon, [::History::Definitions::COMBINATION_IN])
          matching = items.select do |item|
            item.object_taxon == genus || (item.object_taxon.is_a?(Subgenus) && item.object_taxon.genus == genus)
          end
          Act.new(safe_join(['Combined in ', genus.name_with_fossil, ' by']), first_after_others(matching, items - matching))
        end

        def raised_to_species
          items = items_of(terminal_taxon, RANK_ITEMS)
          matching = items.select { |item| item.type == ::History::Definitions::STATUS_AS_SPECIES }
          Act.new('Raised to species by', first_after_others(matching, items - matching))
        end

        def made_subspecies
          species = terminal_taxon.species
          items = items_of(terminal_taxon, RANK_ITEMS)
          matching = items.select do |item|
            item.type == ::History::Definitions::SUBSPECIES_OF && item.object_protonym_id == species.protonym_id
          end
          Act.new(
            safe_join(['Made a subspecies of ', species.name_with_fossil, ' by']),
            first_after_others(matching, items - matching)
          )
        end

        def replacement
          replacement_name = taxon.homonym_replaced_by
          items = items_of(taxon, [::History::Definitions::HOMONYM_REPLACED_BY], with_reference: false)
          matching = items.select { |item| replacement_name && item.object_taxon&.protonym_id == replacement_name.protonym_id }
          raise NotClear, NO_LINE if matching.empty?

          cited = matching.select(&:reference)
          raise NotClear, NO_CITATION if cited.empty?

          Act.new(
            safe_join(['Replaced by ', replacement_name.name_with_fossil, ':']),
            first_after_others(cited, items.select(&:reference) - cited)
          )
        end

        def items_of owner, types, with_reference: true
          all_items = history_items_of(owner)
          raise NotClear, FREEFORM_LINE if all_items.any? { |item| item.taxt_type? && item.taxt.match?(FREEFORM_STATUS_REGEX) }

          items = all_items.select { |item| item.type.in?(types) }
          with_reference ? items.select(&:reference) : items
        end

        def history_items_of owner
          @_history_items_of ||= {}
          @_history_items_of[owner.id] ||=
            owner.history_items_for_taxon.includes(:reference, :object_protonym, :object_taxon).to_a
        end

        def first_after_others matching, others
          raise NotClear, NO_LINE if matching.empty?

          current = matching.reject { |item| others.any? { |other| compare(other, item) == 1 } }
          raise NotClear, LATER_LINE if current.empty?
          if current.any? { |item| others.any? { |other| compare(other, item) != -1 } }
            raise NotClear, SAME_TIME_AS_OTHER
          end

          first = current.find { |item| current.all? { |other| compare(item, other).in?([-1, 0]) } }
          raise NotClear, SEVERAL_FIRST unless first
          raise NotClear, CITATION_NOTE if first.citation_note.present?

          first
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

        def format_acts acts
          phrases = acts.map.with_index do |act, index|
            lead = index.zero? ? act.lead : safe_join([act.lead[0].downcase, act.lead[1..].html_safe])
            safe_join([lead, ' ', AntwebFormatter::CitationLink[act.item.reference, act.item.pages]])
          end
          safe_join(phrases, '; ')
        end
    end
  end
end
