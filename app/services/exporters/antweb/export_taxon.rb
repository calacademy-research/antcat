# frozen_string_literal: true

# The AntWeb export (docs/data-flows.md, section 3): one tab-separated line per taxon, with the 26 columns of
# `HEADER`.
module Exporters
  module Antweb
    class ExportTaxon
      include Service

      HEADER = [
        "antcat id",                #  [0]
        "subfamily",                #  [1]
        "tribe",                    #  [2]
        "genus",                    #  [3]
        "subgenus",                 #  [4]
        "species",                  #  [5]
        "subspecies",               #  [6]
        "author date",              #  [7]
        "author date html",         #  [8]
        "authors",                  #  [9]
        "year",                     # [10]
        "status",                   # [11]
        "available",                # [12]
        "current valid name",       # [13]
        "original combination",     # [14]
        "was original combination", # [15]
        "fossil",                   # [16]
        "taxonomic history html",   # [17]
        "reference id",             # [18]
        "bioregion",                # [19]
        "country",                  # [20]
        "current valid rank",       # [21]
        "hol id",                   # [22]
        "current valid parent",     # [23]
        "homonym replaced by",      # [24]
        "status act html"           # [25]
      ].join("\t")

      attr_private_initialize :taxon

      def call
        antweb_array.map { |value| clean_value(value) }.join("\t")
      end

      private

        # Newlines would end the row and tabs would shift the columns after them, so tabs become spaces.
        def clean_value value
          value.to_s.delete("\n").delete("\r").tr("\t", ' ')
        end

        def antweb_array
          values = Exporters::Antweb::TaxonAttributes[taxon]

          [
            values[:antcat_id],
            values[:subfamily],
            values[:tribe],
            values[:genus],
            values[:subgenus],
            values[:species],
            values[:subspecies],
            values[:author_date],
            values[:author_date_html],
            values[:authors],
            values[:year],
            values[:status],
            boolean_to_string(values[:available]),
            values[:current_valid_name],
            boolean_to_string(values[:original_combination]),
            values[:was_original_combination],
            boolean_to_string(values[:fossil]),
            values[:taxonomic_history_html],
            values[:reference_id],
            values[:bioregion],
            values[:country],
            values[:current_valid_rank],
            values[:hol_id],
            values[:current_valid_parent],
            values[:homonym_replaced_by],
            values[:status_act_html]
          ]
        end

        def boolean_to_string boolean
          case boolean
          when true  then 'TRUE'
          when false then 'FALSE'
          when nil   then nil
          else       raise
          end
        end
    end
  end
end
