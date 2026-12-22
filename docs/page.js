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
