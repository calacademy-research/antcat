# frozen_string_literal: true

# AntWeb export: the values of one taxon's line (names of the ranks, author and year, status, current valid name,
# fossil, history, reference, bioregion and so on).
module Exporters
  module Antweb
    class TaxonAttributes
      include ActionView::Context # For `#tag`.
      include ActionView::Helpers::TagHelper # For `#tag`.
      include Service

      FORMICIDAE = 'Formicidae'
      UNAVAILABLE_STATUSES = [Status::UNAVAILABLE, Status::UNAVAILABLE_MISSPELLING]

      attr_private_initialize :taxon

      def call
        attributes
      end

      private

        def attributes
          {
            antcat_id:                taxon.id,
            subfamily:                taxonomic_attributes[:subfamily],
            tribe:                    taxonomic_attributes[:tribe],
            genus:                    taxonomic_attributes[:genus],
            subgenus:                 taxonomic_attributes[:subgenus],
            species:                  taxonomic_attributes[:species],
            subspecies:               taxonomic_attributes[:subspecies],
            author_date:              taxon.author_citation,
            author_date_html:         authorship_html_string,
            authors:                  taxon.authorship_reference.key.authors_for_key,
            year:                     taxon.authorship_reference.year,
            status:                   taxon.status,
            available:                available_name?,
            current_valid_name:       current_valid_name,
            original_combination:     taxon.original_combination?,
            was_original_combination: original_combination&.name&.name,
            fossil:                   taxon.protonym.fossil?,
            taxonomic_history_html:   taxonomic_history_html,
            reference_id:             taxon.authorship_reference.id,
            bioregion:                taxon.protonym.bioregion,
            country:                  taxon.protonym.locality,
            current_valid_rank:       taxon.class.to_s,
            hol_id:                   taxon.hol_id,
            current_valid_parent:     current_valid_parent&.name&.name || FORMICIDAE,
            homonym_replaced_by:      homonym_replaced_by,
            status_act_html:          Exporters::Antweb::StatusAct[taxon].html
          }
        end

        def taxonomic_attributes
          @_taxonomic_attributes ||= Exporters::Antweb::TaxonomicAttributes[taxon]
        end

        def authorship_html_string
          reference = taxon.authorship_reference
          tag.span reference.key_with_suffixed_year, title: reference.decorate.plain_text
        end

        def current_valid_name
          # Follow the chain to the terminal (valid) taxon: `current_taxon` alone can be a synonym,
          # e.g. for an obsolete combination of a junior synonym.
          return unless taxon.current_taxon
          # The subfamily of the valid name, not of this name: an old combination can sit in another subfamily
          # (Formica caespitum, valid name Tetramorium caespitum in Myrmicinae). AntWeb drops a row whose
          # "subfamily valid name" it does not hold.
          valid_taxon = taxon.now_taxon
          "#{subfamily_of(valid_taxon)} #{valid_taxon.name.name}"
        end

        # TaxonomicAttributes has no infrasubspecies rank (an obsolete combination can point to an unavailable
        # quadrinomial, e.g. Messor galla rufula, 440189); a species-group taxon has its genus's subfamily.
        def subfamily_of other_taxon
          ranked_taxon = other_taxon.is_a?(Infrasubspecies) ? other_taxon.genus : other_taxon
          Exporters::Antweb::TaxonomicAttributes[ranked_taxon][:subfamily]
        end

        # Whether the name is available (ICZN), not whether it is valid. An obsolete combination is as available
        # as the name it is a combination of.
        def available_name?
          name_taxon = taxon
          seen_ids = Set[taxon.id]
          while name_taxon.status == Status::OBSOLETE_COMBINATION &&
              (next_taxon = name_taxon.current_taxon) && seen_ids.add?(next_taxon.id)
            name_taxon = next_taxon
          end
          !name_taxon.status.in?(UNAVAILABLE_STATUSES)
        end

        # For a junior homonym: subfamily and valid name of its replacement, followed to the valid taxon. For display
        # and curation on AntWeb only: specimens filed under the homonym's name may belong to another taxon of the
        # same name, so AntWeb must not move them by this column (Brian Fisher and AntWeb, 25 Dec 2026).
        def homonym_replaced_by
          replacement = taxon.homonym_replaced_by
          return unless replacement

          valid_replacement = replacement.now_taxon
          "#{subfamily_of(valid_replacement)} #{valid_replacement.name.name}"
        end

        def original_combination
          taxon.class.where(original_combination: true, current_taxon: taxon).first
        end

        def taxonomic_history_html
          valid_only_statistics = ::Taxa::Statistics::FetchStatistics[taxon, valid_only: true]

          tag.div class: 'antcat_taxon' do # NOTE: `.antcat_taxon` is used on AntWeb.
            content = ''.html_safe
            content << ::Taxa::Statistics::FormatStatistics[valid_only_statistics]
            content << Exporters::Antweb::History::ProtonymSynopsis[taxon]
            content << Exporters::Antweb::History::HistoryItems[taxon]
            content << Exporters::Antweb::History::ChildList[taxon]
            content << Exporters::Antweb::History::ReferenceSections[taxon]
          end
        end

        # The parent of the valid name (of this name when it has no current taxon: valid, homonym, unavailable...).
        def current_valid_parent
          source = taxon.current_taxon ? taxon.now_taxon : taxon
          return unless source.parent

          parent = source.parent.is_a?(Subgenus) ? source.parent.parent : source.parent
          parent.current_taxon || parent
        end
    end
  end
end
