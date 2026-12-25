'use strict'
const $ = selector => document.querySelector(selector)
const all = selector => [...document.querySelectorAll(selector)]
const display = $('#demo')
const buttons = all('#switch button')
const copy = all('[data-ru]')
copy.forEach(el => { el.dataset.en = el.textContent })
let ru = navigator.language.startsWith('ru')
let selection = 0
let end = null
let left = 1500

function tick() {
  const now = new Date()
  const locale = ru ? 'ru-RU' : 'en-US'
  const clock = now.toLocaleTimeString(locale, {hour:'2-digit', minute:'2-digit',hourCycle:'h23'})
  all('.clock,time').forEach(el => { el.textContent = clock })
  $('.today').textContent = now.toLocaleDateString(locale,{weekday:'short', month:'long', day:'numeric'})
  $('.month').textContent = now.toLocaleDateString(locale,{month:'long'})
  $('.day').textContent = now.getDate()
  if (end !== null) {
    left = Math.max(0, Math.ceil((end - Date.now())/1000))
    if (!left) end = null
  }
  $('#duration').textContent = [Math.floor(left/60),left%60].map(n => String(n).padStart(2,'0')).join(':')
  $('#run').textContent = end ? 'Ⅱ' : '▶︎'
  $('#run').ariaLabel = end ? (ru ? 'Пауза' : 'Pause timer') : (ru ? 'Старт' : 'Start timer')
}

function expand(open) {
  $('#island').classList.toggle('expanded',open)
  $('#open').setAttribute('aria-expanded',String(open))
  $('#open').ariaLabel = ru ? 'Чёлка' : 'Notch'
  $('#tray').inert = !open
  $('#collapse').textContent = open ? (ru ? 'Свернуть чёлку' : 'Collapse notch') : (ru ? 'Раскрыть чёлку' : 'Expand notch')
}

function translate() {
  document.documentElement.lang = ru ? 'ru' : 'en'
  copy.forEach(el => {el.textContent = el.dataset[ru ? 'ru' : 'en']})
  $('#lang').textContent = ru ? 'EN' : 'RU'
  $('#lang').ariaLabel = ru ? 'English' : 'Русский'
  expand($('#island').classList.contains('expanded'))
  tick()
}

function select(index) {
  selection = (index+buttons.length)%buttons.length
  buttons.forEach((el,i) => el.setAttribute('aria-pressed',String(i===selection)))
}
function show(mode) {
  display.dataset.mode = mode
  all('#modes button').forEach(el => el.setAttribute('aria-pressed',String(el.dataset.mode === mode)))
  expand(mode === 'notch')
}
function toggleTray() {
  if (display.dataset.mode !== 'notch') show('notch')
  else expand(!$('#island').classList.contains('expanded'))
}
function cycle() {
  display.dataset.style = ((Number(display.dataset.style)||0)+1)%3
}
$('#lang').onclick = () => {ru = !ru; translate()}
all('#modes button').forEach(el => { el.onclick = () => show(el.dataset.mode) })
buttons.forEach((el,i) => { el.onclick = () => select(i) })
$('#next').onclick = () => select(selection+1)
$('#collapse').onclick = $('#open').onclick = toggleTray
$('#run').onclick = () => {
  if (end) { tick(); end=null }
  else { if (!left) left=1500; end=Date.now()+1000*left }
  tick()
}
$('#reset').onclick = () => {end=null;left=1500;tick()}
$('#theme').onclick = cycle
all('[data-cycle]').forEach(el => {el.onclick = () => {show('widgets');cycle()}})
display.addEventListener('keydown', event => {
  if(event.key==='Escape') expand(false)
  if (display.dataset.mode !== 'switcher' || !['ArrowRight','ArrowLeft'].includes(event.key)) return
  event.preventDefault()
  select(selection + (event.key==='ArrowRight'?1:-1))
  buttons[selection].focus()
})
translate()
setInterval(tick,1000)
