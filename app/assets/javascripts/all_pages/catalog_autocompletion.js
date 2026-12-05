$(() => {
  const taxa = new Bloodhound({
    datumTokenizer: Bloodhound.tokenizers.whitespace,
    queryTokenizer: Bloodhound.tokenizers.whitespace,
    remote: {
      url: '/catalog/autocomplete.json?q=%QUERY',
      wildcard: '%QUERY',
    },
  })

  const taxaDataSet = {
    name: 'taxa',
    limit: Infinity,
    displayKey: 'plaintext_name',
    source: taxa.ttAdapter(),
    templates: {
      header: `<h5 class="text-base font-bold">
  Taxon results <small>(first 10)</small>
</h5>`,
      empty: () => (AntCat.cloudflareChallenged
        ? `<div class="text-sm p-2">${AntCat.cloudflareChallengeMessage}</div>`
        : `<div class="text-sm p-2">
  <div class="mb-2">Unable to find any taxa that match the current query</div>
  <a class="!text-ac-blue-text" href="/catalog/search">Show advanced search form</a>
</div>`),
      suggestion: (taxon) => `<p><span class='${taxon.css_classes}'>${taxon.name_with_fossil}</span> <small>${AntCat.escapeHtml(taxon.author_citation)}</small></p>`,
    },
  }

  const protonyms = new Bloodhound({
    datumTokenizer: Bloodhound.tokenizers.whitespace,
    queryTokenizer: Bloodhound.tokenizers.whitespace,
    remote: {
      url: '/protonyms/autocomplete.json?qq=%QUERY',
      wildcard: '%QUERY',
    },
  })

  const protonymsDataSet = {
    name: 'protonyms',
    limit: Infinity,
    displayKey: 'plaintext_name',
    source: protonyms.ttAdapter(),
    templates: {
      header: '<h5 class="text-base font-bold mt-4">Protonym results <small>(first 10)</small></h5>',
      empty: () => (AntCat.cloudflareChallenged
        ? ''
        : '<div class="text-sm p-2">Unable to find any protonyms that match the current query</div>'),
      suggestion: (protonym) => `<p><span class='protonym'>${protonym.name_with_fossil}</span> <small>${AntCat.escapeHtml(protonym.author_citation)}</small></p>`,
    },
  }

  const options = {
    hint: true,
    highlight: true,
    minLength: 1,
  }

  const typeahead = $('input.typeahead-taxa-js-hook').typeahead(options, taxaDataSet, protonymsDataSet)
  typeahead.on('typeahead:selected', (_event, suggestion) => {
    window.location.href = suggestion.url
  })
})
