// Cloudflare checks a browser again after a while ("Just a moment..."). A background request
// made after that point (search suggestions, previews, autocompletes, name checks) gets the
// check page instead of its data, and a background request cannot show that page. Without this
// file the search box then says that no taxa match, as if the name did not exist.
//
// Cloudflare marks such a response with status 403 and the header `cf-mitigated: challenge`.
// When one arrives, a notice at the top of the page asks the reader to reload, which shows the
// check; after it, everything works again. Requests are not changed or retried.
AntCat.cloudflareChallenged = false

AntCat.isCloudflareChallenge = (status, mitigatedHeader) => (
  status === 403 && mitigatedHeader === 'challenge'
)

AntCat.cloudflareChallengeMessage = 'AntCat needs to check your browser again before it can answer. '
  + 'Reload the page to continue. If you are editing, copy any unsaved text first.'

AntCat.showCloudflareChallengeNotice = () => {
  if (AntCat.cloudflareChallenged) return
  AntCat.cloudflareChallenged = true

  const notice = document.createElement('div')
  notice.id = 'cloudflare-challenge-notice'
  notice.setAttribute('role', 'alert')
  notice.className = 'fixed top-0 inset-x-0 z-50 bg-amber-100 text-zinc-900 border-b border-amber-400 px-4 py-3 text-center text-sm'
  notice.innerHTML = `${AntCat.cloudflareChallengeMessage}
    <button type="button" class="ml-2 font-bold underline">Reload the page</button>`
  notice.querySelector('button').addEventListener('click', () => window.location.reload())
  document.body.prepend(notice)
}

// jQuery requests (the search box, reference and author autocompletes, previews). A prefilter
// runs before the request's own callbacks are attached, so the notice is shown (and the flag
// set) before the search box decides what to display.
$.ajaxPrefilter((_options, _originalOptions, jqXHR) => {
  jqXHR.fail(() => {
    if (AntCat.isCloudflareChallenge(jqXHR.status, jqXHR.getResponseHeader('cf-mitigated'))) {
      AntCat.showCloudflareChallengeNotice()
    }
  })
})

// `fetch` requests (Stimulus controllers, Markdown preview, name checks). The response is
// passed on unchanged.
if (window.fetch) {
  const originalFetch = window.fetch.bind(window)
  window.fetch = (...args) => originalFetch(...args).then((response) => {
    if (AntCat.isCloudflareChallenge(response.status, response.headers.get('cf-mitigated'))) {
      AntCat.showCloudflareChallengeNotice()
    }
    return response
  })
}
