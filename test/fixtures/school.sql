CREATE TABLE students (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL
);
CREATE TABLE scores (
  id INTEGER PRIMARY KEY,
  student_id INTEGER NOT NULL REFERENCES students(id),
  marks INTEGER NOT NULL CHECK (marks BETWEEN 0 AND 100)
);
INSERT INTO students VALUES (1, 'Mira'), (2, 'Arjun'), (3, 'Neha');
INSERT INTO scores VALUES (1,1,87), (2,1,92), (3,2,80);
