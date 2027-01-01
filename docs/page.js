const ru = document.documentElement.lang === 'ru'
const message = (english, russian) => ru ? russian : english

document.querySelectorAll('.languages a').forEach(link => {
  const target = new URL(link.href)
  const updateLink = () => {
    target.search = location.search
    target.searchParams.set('lang', link.lang)
    target.hash = location.hash
    link.href = target.href
  }
  updateLink()
  window.addEventListener('hashchange', updateLink)
})

const flower = document.querySelector('.petals')
for (let angle = 0; angle < 360; angle += 45) {
  const petal = document.createElement('i')
  petal.style.setProperty('--angle', angle + 'deg')
  flower.append(petal)
}

const questions = ru ? [
  'Прогулка помогла 2 раза из 3. Что было общего у этих двух дней?',
  'Прогулка помогла 1 раз из 3. Что попробуешь изменить в следующий раз?',
  'Прогулка помогла 1 раз из 2. Пятницу пока не учитываем.'
] : [
  'The walk helped in 2 of 3 rated attempts. What was different on those two days?',
  'The walk helped in 1 of 3 rated attempts. What would you change next time?',
  'The walk helped in 1 of 2 rated attempts. Your third result is still undecided.'
]
const choices = document.querySelectorAll('.choices button')
choices.forEach((choice, index) => {
  choice.addEventListener('click', () => {
    choices.forEach(button => button.setAttribute('aria-pressed', String(button === choice)))
    document.querySelector('#question blockquote').textContent = questions[index]
    document.querySelector('#last-result').textContent = ['✓','−','?'][index]
  })
})

const screens = ru ? [
  ['RU-Capture', 'Запись идеи или личной заметки'],
  ['RU-Words', 'Повторяющееся слово и записи за семь дней'],
  ['RU-Outcome', 'Ожидания от прогулки после работы и её результат'],
  ['RU-Discover', 'Оценки прогулок за неделю и ссылки на записи'],
  ['RU-Podcast', 'Проигрыватель и текст личного подкаста за неделю'],
  ['RU-Manual', 'Подтверждённый вывод в разделе «Мои выводы»'],
  ['RU-Feed', 'Примеры вымышленных историй в ленте «Лента»']
] : [
  ['Capture', 'Capture an idea or a private note'],
  ['Words', 'A recurring word and its source entries over seven writing days'],
  ['Outcome', 'An experiment with its original expectation and first result'],
  ['Discover', 'A weekly summary with supporting entries'],
  ['Podcast', 'A local podcast player and a transcript you can review'],
  ['Manual', 'A confirmed lesson in My takeaways'],
  ['FirstFeed', 'Preview of the optional public feed in The Inner']
]
const screen = document.querySelector('#screen')
document.querySelectorAll('details').forEach((section, index) => {
  section.addEventListener('toggle', () => {
    if (!section.open) return
    const [image, description] = screens[index]
    screen.src = '/assets/' + image + '.webp'
    screen.alt = description
  })
})

const feedback = document.querySelector('#feedback-form')
const submit = feedback.querySelector('[type=submit]')
submit.disabled = false
feedback.addEventListener('submit', async event => {
  event.preventDefault()
  const status = document.querySelector('#feedback-status')
  const payload = Object.fromEntries(new FormData(feedback))
  payload.need = payload.need.trim()
  if (!payload.need) {
    status.textContent = message('Please write a few words before sending.', 'Напиши пару слов перед отправкой.')
    feedback.elements.need.focus()
    return
  }
  if (submit.disabled) return
  submit.disabled = true
  status.textContent = message('Sending…', 'Отправляем…')
  try {
    const response = await fetch(feedback.action, {
      method: 'POST', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify(payload), signal: AbortSignal.timeout(15000)
    })
    if (!response.ok) throw new Error()
    feedback.reset()
    status.textContent = local ? message('Thank you. Test feedback saved on this Mac.', 'Спасибо! Тестовый отзыв сохранён на этом Mac.') : message('Thank you. Your feedback has reached the team.', 'Спасибо! Команда получила ваш отзыв.')
  } catch {
    status.textContent = message('We couldn’t send this. Your answer is still here. Please try again.', 'Не удалось отправить отзыв. Текст остался в форме. Попробуй ещё раз.')
  } finally { submit.disabled = false }
})

// Set this to the published respondent link to offer the longer survey as well.
const surveyURL = ''
if (surveyURL) {
  const link = document.querySelector('#google-feedback')
  link.href = surveyURL
  link.hidden = false
}


const local = ['127.0.0.1','localhost'].includes(location.hostname)
const interest = document.querySelector('#interest')
const invite = interest.querySelector('button')
const result = document.querySelector('#interest-status')
if (local) {
  interest.querySelector('small').textContent = message('Local preview · Use a test address. Saved on this Mac only. No emails are sent.', 'Локальный просмотр. Укажи тестовый адрес. Заявка сохранится только на этом Mac, письма не отправляются.')
  document.querySelector('#feedback-title + p').textContent = message('Local preview · Feedback stays on this Mac. Use fictional information.', 'Локальный просмотр. Отзыв останется на этом Mac. Используй вымышленные данные.')
}
invite.disabled = false
interest.addEventListener('submit',async event => {
  event.preventDefault()
  if(invite.disabled) return
  const payload = Object.fromEntries(new FormData(interest))
  invite.disabled = true
  result.textContent = message('Saving…', 'Сохраняем…')
  try {
    const response = await fetch(interest.action,{method:'POST',headers:{'Content-Type':'application/json'},
      body: JSON.stringify(payload),signal:AbortSignal.timeout(12000)})
    if(!response.ok) throw Error()
    interest.reset()
    result.textContent = local ? message('Test request saved on this Mac.', 'Тестовая заявка сохранена на этом Mac.') : message('You’re on the list. We’ll email you when a place opens.', 'Вы в списке. Когда появится место, пришлём приглашение на почту.')
  } catch {
    result.textContent = message('We couldn’t save your request. Please check the email and try again.', 'Не удалось сохранить заявку. Проверь адрес и попробуй ещё раз.')
  } finally {invite.disabled=false}
})


const menuButton = document.querySelector('#menu-button')
const menu = document.querySelector('#sections')
function toggleMenu(show) {
  menu.hidden = !show
  menuButton.setAttribute('aria-expanded', String(show))
}
menuButton.addEventListener('click', () => toggleMenu(menu.hidden))
document.addEventListener('click', event => {
  if (!menuButton.contains(event.target) && !menu.hidden) toggleMenu(false)
})
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && !menu.hidden) {
    toggleMenu(false)
    menuButton.focus()
  }
})
window.addEventListener('pageshow', () => toggleMenu(false))

const poll = document.querySelector('#plus-poll')
const sendVote = poll.querySelector('button')
const voteStatus = poll.querySelector('[role=status]')
if (local) voteStatus.textContent = message('Test vote · Saved on this Mac only.', 'Тестовый ответ сохранится только на этом Mac.')
sendVote.disabled = false
poll.addEventListener('submit', async event => {
  event.preventDefault()
  const choice = new FormData(poll).get('choice')
  if (sendVote.disabled || !choice) return
  sendVote.disabled = true
  const offer = ru ? 'RU RUB299/month RUB99/once' : 'EN USD2.99/month USD0.99/once'
  try {
    const response = await fetch(poll.action, {method: 'POST',
      headers: {'Content-Type':'application/json'},
      body: JSON.stringify({need:'[brief-v2] ' + offer + ' ' + choice}),
      signal: AbortSignal.timeout(12000)})
    if (!response.ok) throw Error()
    poll.querySelector('fieldset').disabled = true
    sendVote.hidden = true
    voteStatus.textContent = local ? message('Test answer saved on this Mac.', 'Ответ сохранён на этом Mac.') :
      message('Thanks! Your answer has been recorded.', 'Спасибо! Ответ записан.')
  } catch {
    sendVote.disabled = false
    voteStatus.textContent = message('Could not send. Try again.', 'Не удалось отправить. Попробуй ещё раз.')
  }
})
