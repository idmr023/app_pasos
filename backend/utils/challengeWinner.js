/**
 * Ganador de un reto según los pasos de cada participante ({ userId: total }).
 * null si nadie registró pasos o si empatan (igual que las apuestas, que en
 * empate se devuelven).
 */
function winnerOf(totals) {
  const sorted = Object.entries(totals).sort((a, b) => b[1] - a[1]);
  if (!sorted.length || sorted[0][1] <= 0) return null;
  if (sorted.length > 1 && sorted[1][1] === sorted[0][1]) return null;
  return sorted[0][0];
}

module.exports = { winnerOf };
