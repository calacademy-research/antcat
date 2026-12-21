# frozen_string_literal: true

module DatabaseScripts
  class HistoryItemsWithRefTagsAsAuthorCitations < DatabaseScript
    LIMIT = 100
    TAX_AND_REF_TAGS_REGEX = /\{#{Taxt::TAX_TAG} (?<tax_id>[0-9]+)\} \{#{Taxt::REF_TAG} (?<ref_id>[0-9]+)\}/

    def statistics
      <<~STR.html_safe
        Results: #{results.limit(nil).count} (showing first #{LIMIT})<br>
      STR
    end

    def results
      candidates.where.not(id: ids_citing_only_misspellings).limit(LIMIT)
    end

    def render
      as_table do |t|
        t.header 'History item', 'Taxon', 'Status', 'taxt', 'Quick fix', 'Converted to taxac', "Check usage"
        t.rows do |history_item|
          taxt = history_item.taxt
          taxon = history_item.terminal_taxon

          usage_string, matches = check_usage taxt

          converted_to_taxac = QuickAndDirtyFixes::ConvertTaxToTaxacTags[taxt]
          show_quick_fix_link = (converted_to_taxac != taxt) && matches

          [
            link_to(history_item.id, history_item_path(history_item)),
            taxon_link(taxon),
            taxon.status,
            Detax[taxt],

            (quick_fix_link(history_item) if show_quick_fix_link),
            (show_quick_fix_link ? Detax[converted_to_taxac] : bold_warning('no changes and/or mismatch - must be updated manually')),

            usage_string
          ]
        end
      end
    end

    private

      def candidates
        HistoryItem.taxts_only.
          where("taxt REGEXP ?", "\\{#{Taxt::TAX_TAG} [0-9]+\\} \\{#{Taxt::REF_TAG} [0-9]+\\}").
          where.not("taxt LIKE ?", "%nomen nudum%")
      end

      # The reference after a misspelling is the work that misspelled the name, not the author citation of the name.
      def ids_citing_only_misspellings
        tax_ids_by_item = candidates.pluck(:id, :taxt).to_h do |id, taxt|
          [id, taxt.scan(TAX_AND_REF_TAGS_REGEX).map { |(tax_id, _ref_id)| tax_id.to_i }]
        end
        misspelling_ids = Taxon.where(id: tax_ids_by_item.values.flatten.uniq, status: Status::UNAVAILABLE_MISSPELLING).ids

        tax_ids_by_item.select { |_id, tax_ids| (tax_ids - misspelling_ids).empty? }.keys
      end

      def check_usage taxt
        matches = true

        ids = taxt.scan(TAX_AND_REF_TAGS_REGEX)

        string = +''
        ids.each do |(tax_id, ref_id)|
          taxon = Taxon.find(tax_id)
          reference = Reference.find(ref_id)

          string << CatalogFormatter.link_to_taxon(taxon)
          string << ' '
          string << if taxon.authorship_reference == reference
                      'tax/ref matches'
                    else
                      matches = false
                      bold_warning('tax/ref do not match')
                    end
          string << '<br><br>'
        end
        [string, matches]
      end

      def quick_fix_link history_item
        link_to 'Convert to taxac!', convert_to_taxac_tags_quick_and_dirty_fix_path(history_item_id: history_item.id),
          method: :post, remote: true, class: 'btn-danger'
      end
  end
end

__END__

title: History items with <code>ref</code> tags as author citations

section: regression-test
tags: [taxt-hist, has-quick-fix]

description: >
  Items that only cite unavailable misspellings this way are excluded: there, the reference is the work that
  misspelled the name.


  **Note that "tax/ref matches" in the "Check usage" column just means that the ID for `ref` tag
  is the same as the reference ID of the taxon's protonym -- both may be incorrect.**


  Use the "Convert to taxac!" button to quickly replace all `tax` + `ref` tag combinations
  for a history item with a `taxac` tag for the taxon. Refresh the page to get rid cleaned items.
  The link is only visible if the tags match, but like mentioned above, they may match but both may be incorrect.


  Page numbers are not removed when using the quick-fix button;
  they can be removed with the quick-fix button in %dbscript:TaxacTagsWithPageNumbers

related_scripts:
  - HistoryItemsWithRefTagsAsAuthorCitations
  - TaxacTagsWithPageNumbers
