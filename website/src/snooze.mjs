// Example alarm at 07:00 with a five-minute snooze and a 07:20 cutoff.
export function example(minute) {
  const clock = n => '07:' + String(n).padStart(2, '0');
  if (minute >= 20) {
    return { time: clock(minute), message: 'Jetzt ist Schluss mit Snooze. Nach „Stopp“ klingelt es erneut, bis du deine Aufgabe geschafft hast.' };
  }
  const rest = Math.min(5, 20 - minute);
  const duration = rest === 1 ? 'eine Minute' : rest + ' Minuten';
  return { time: clock(minute), message: 'Noch ' + duration + '. Der Wecker klingelt um ' + clock(minute + rest) + ' Uhr wieder.' };
}
