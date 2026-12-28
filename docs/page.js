const flower = document.querySelector('.petals')
for (let angle = 0; angle < 360; angle += 45) {
  const petal = document.createElement('i')
  petal.style.setProperty('--angle', angle + 'deg')
  flower.append(petal)
}

const questions = [
  'What would make the rest of today a little easier?',
  'What part of work is still on your mind?',
  'Which moment from today would you like to remember?'
]
const choices = document.querySelectorAll('.choices button')
choices.forEach((choice, index) => {
  choice.addEventListener('click', () => {
    choices.forEach(button => button.setAttribute('aria-pressed', String(button === choice)))
    document.querySelector('blockquote').textContent = questions[index]
  })
})

const screens = [
  ['Journal', 'Journal timeline with sample entries'],
  ['TodayDark', 'Today screen in dark mode'],
  ['Insights', 'Weekly check-in averages and sleep chart']
]
const screen = document.querySelector('#screen')
document.querySelectorAll('details').forEach((section, index) => {
  section.addEventListener('toggle', () => {
    if (!section.open) return
    const [image, description] = screens[index]
    screen.src = 'assets/' + image + '.webp'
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
    status.textContent = 'Please write a few words before sending.'
    feedback.elements.need.focus()
    return
  }
  if (submit.disabled) return
  submit.disabled = true
  status.textContent = 'Sending…'
  try {
    const response = await fetch(feedback.action, {
      method: 'POST', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify(payload), signal: AbortSignal.timeout(15000)
    })
    if (!response.ok) throw new Error()
    feedback.reset()
    status.textContent = 'Thank you. Your feedback has reached the team.'
  } catch {
    status.textContent = 'We couldn’t send this. Your answer is still here. Please try again.'
  } finally { submit.disabled = false }
})

// Set this to the published respondent link to offer the longer survey as well.
const surveyURL = ''
if (surveyURL) {
  const link = document.querySelector('#google-feedback')
  link.href = surveyURL
  link.hidden = false
}
