const flower = document.querySelector('.petals')
for (let angle = 0; angle < 360; angle += 45) {
  const petal = document.createElement('i')
  petal.style.setProperty('--angle', angle + 'deg')
  flower.append(petal)
}

const questions = [
  'Что могло бы немного облегчить остаток дня?',
  'О чём из рабочего дня вы всё ещё думаете?',
  'Какой момент сегодняшнего дня вам хочется запомнить?'
]
const choices = document.querySelectorAll('.choices button')
choices.forEach((choice, index) => {
  choice.addEventListener('click', () => {
    choices.forEach(button => button.setAttribute('aria-pressed', String(button === choice)))
    document.querySelector('blockquote').textContent = questions[index]
  })
})

const screens = [
  ['Journal', 'Дневник с демонстрационными записями'],
  ['TodayDark', 'Экран дня в тёмной теме'],
  ['Insights', 'Обзор оценок и график сна за неделю']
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
