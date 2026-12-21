# frozen_string_literal: true

module DatabaseScripts
  class ReferencesWithDisagreeingYearAndDate < DatabaseScript
    def results
      Reference.where.not("date REGEXP CONCAT('^', year)").
        where.not(<<~SQL.squish)
          online_early = TRUE AND stated_year IS NOT NULL AND stated_year <> '' AND date LIKE CONCAT(stated_year, '%')
        SQL
    end

    def render
      as_table do |t|
        t.header 'Reference', 'Date', 'Formatted date', 'Year'
        t.rows do |reference|
          [
            reference_link(reference),
            reference.date,
            References::FormatDate[reference.date],
            reference.year
          ]
        end
      end
    end
  end
end

__END__

section: regression-test
tags: [references, disagreeing-data]

description: >
  The date is that of the printed version. For a reference marked "online early" it may therefore start with the
  stated year (the printed year) instead of the year (the year of publication online).

related_scripts:
  - ReferencesWithDisagreeingYearAndDate
