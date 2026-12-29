# Cherche des à-coups dans la position du chat relevée à chaque image (temps x y rebord) pendant le test GitHub.
import sys
rows = [l.split() for l in open(sys.argv[1]) if len(l.split()) == 4]
rows = [(float(t), float(x), float(y), k) for t, x, y, k in rows]
assert len(rows) > 60, f"trop peu de relevés : {len(rows)}"
# avant que le test ne le place en x = 770, le chat vit sa vie : ses bonds vers le curseur ne sont pas des à-coups
rows = rows[next((i for i, r in enumerate(rows) if r[1] == 770), len(rows)):]
windows = [i for i, r in enumerate(rows) if r[3] not in ("-", "-1", "-2")]
assert windows, "le chat ne s'est jamais posé sur la fenêtre"
last = windows[-1]
fall = rows[last:]
end = next((i for i, r in enumerate(fall) if r[3] in ("-1", "-2")), None)
assert end, "fenêtre fermée : le chat n'est pas retombé sur le sol ou le Dock"
for a, b in zip(fall[:end], fall[1:end + 1]):
    assert b[2] <= a[2] + 1, f"il remonte pendant sa chute : {a} -> {b}"
    assert abs(b[1] - a[1]) < 15, f"il se décale pendant sa chute : {a} -> {b}"
first = next(i for i in windows if all(r[3] not in ("-", "-1", "-2") for r in rows[i:i + 10]))
for a, b in zip(rows[first:last], rows[first + 1:last + 1]):
    assert abs(b[1] - a[1]) < 15 and abs(b[2] - a[2]) < 15, f"à-coup sur la fenêtre : {a} -> {b}"
print(f"chat stable : {len(rows)} images, {len(windows)} sur la fenêtre, chute en {end} images")
