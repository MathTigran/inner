// Run before rendering. Direct links to /ru/ stay in Russian even on an English device.
(() => {
  const page = document.documentElement.lang
  const url = new URL(location.href)
  const requested = url.searchParams.get('lang')
  const valid = value => value === 'en' || value === 'ru'
  const key = 'theinner.language'
  let target = page
  if (valid(requested)) {
    target = requested
    try { localStorage.setItem(key, target) } catch {}
    url.searchParams.delete('lang')
  } else if (page === 'en') {
    let saved
    try { saved = localStorage.getItem(key) } catch {}
    const language = navigator.languages?.[0] || navigator.language || 'en'
    target = valid(saved) ? saved : (/^ru([-_]|$)/i.test(language) ? 'ru' : 'en')
  }
  if (target !== page) {
    url.pathname = target === 'ru' ? '/ru/' : '/'
    // Keep an explicit selection on the next page even if storage is blocked.
    if (valid(requested)) url.searchParams.set('lang', target)
    location.replace(url.href)
  } else if (valid(requested)) {
    history.replaceState(history.state, '', url.href)
  }
})()
