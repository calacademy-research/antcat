# frozen_string_literal: true

module DatabaseScripts
  class ExtantTaxaInFossilGenera < DatabaseScript
    def results
      # An obsolete combination records a published placement, which may be in a genus that is now fossil only.
      SpeciesGroupTaxon.extant.
        where.not(status: Status::OBSOLETE_COMBINATION).
        joins(genus: :protonym).where(protonyms_taxa: { fossil: true })
    end

    def render
      as_table do |t|
        t.header 'Species or subspecies', 'Status', 'Genus', 'Genus status'

        t.rows do |taxon|
          [
            taxon_link(taxon),
            taxon.status,
            taxon_link(taxon.genus),
            taxon.genus.status
          ]
        end
      end
    end
  end
end

__END__

section: regression-test
tags: [taxa, disagreeing-data]

issue_description: The parent of this taxon is fossil, but this taxon is extant.

description: >
  Obsolete combinations are excluded: living species have been placed in genera that are now fossil only
  (for example *Prionomyrmex macrops*).

related_scripts:
  - ExtantTaxaInFossilGenera
  - ValidTaxaWithNonValidParents
