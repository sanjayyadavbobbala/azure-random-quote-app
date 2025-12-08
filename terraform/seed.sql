IF NOT EXISTS (SELECT * FROM sys.tables WHERE name = 'Quotes')
BEGIN
    CREATE TABLE Quotes (
        Id INT IDENTITY(1,1) PRIMARY KEY,
        Text NVARCHAR(400) NOT NULL,
        Author NVARCHAR(200) NULL,
        CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()
    );
END;

IF NOT EXISTS (SELECT 1 FROM Quotes)
BEGIN
    INSERT INTO Quotes (Text, Author) VALUES
    (N'The only limit to our realization of tomorrow is our doubts of today.', N'Franklin D. Roosevelt'),
    (N'In the middle of difficulty lies opportunity.', N'Albert Einstein'),
    (N'Success is not final, failure is not fatal: it is the courage to continue that counts.', N'Winston Churchill'),
    (N'Do not watch the clock. Do what it does. Keep going.', N'Sam Levenson'),
    (N'Life is 10% what happens to us and 90% how we react to it.', N'Charles R. Swindoll'),
    (N'You miss 100% of the shots you dont take.', N'Wayne Gretzky'),
    (N'It always seems impossible until its done.', N'Nelson Mandela'),
    (N'The future depends on what you do today.', N'Mahatma Gandhi'),
    (N'Stay hungry, stay foolish.', N'Steve Jobs'),
    (N'Whether you think you can or you think you cant, youre right.', N'Henry Ford');
END;
