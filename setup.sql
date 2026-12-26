:ON ERROR EXIT
-- Run in SQLCMD mode against an isolated instance. Keep existing databases intact.
USE master;
GO
IF DB_ID(N'SRMS') IS NOT NULL
    THROW 51000, 'SRMS already exists. Use a fresh development instance.', 1;
GO
CREATE DATABASE SRMS;
GO

USE SRMS;
GO
-- PART 1: Database created above. Run once on a fresh server.

-- PART 2: ENCRYPTION SETUP
CREATE MASTER KEY ENCRYPTION BY PASSWORD = '$(SRMS_MASTER_KEY)';
CREATE CERTIFICATE TableEncCert WITH SUBJECT = 'Table-Level Encryption';
CREATE SYMMETRIC KEY TableEncKey WITH ALGORITHM = AES_256
ENCRYPTION BY CERTIFICATE TableEncCert;
GO

-- PART 3: CREATE TABLES
CREATE FUNCTION dbo.fn_SecurityLevel (@level VARCHAR(2))
RETURNS INT AS BEGIN
    RETURN CASE UPPER(@level) 
		WHEN 'U' THEN 1 
		WHEN 'C' THEN 2
        WHEN 'S' THEN 3 
		WHEN 'TS' THEN 4 
		ELSE 0 END;
END;
GO
-- One table policy shared by constraints, access checks and flow checks.
CREATE FUNCTION dbo.fn_TableClass (@TableName SYSNAME)
RETURNS VARCHAR(2) AS BEGIN
    RETURN CASE
        WHEN @TableName = 'COURSE' THEN 'U'
        WHEN @TableName IN ('STUDENT','INSTRUCTOR','TA','ADMIN_PROFILE',
                            'STUDENT_COURSES','COURSE_TAS','ROLE_REQUESTS') THEN 'C'
        WHEN @TableName IN ('GRADES','ATTENDANCE') THEN 'S'
        WHEN @TableName = 'USERS' THEN 'TS'
        ELSE NULL END;
END;
GO
-- TC is the row label. Fixed C_ labels are computed and cannot be edited.
-- Variable C_ labels are restricted to the range from the field minimum to TC.
CREATE TABLE dbo.USERS (
    Username VARBINARY(256) PRIMARY KEY,
    C_Username VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (C_Username IN ('C','S','TS')),
    [Password] VARBINARY(256) NOT NULL, 
	C_Password AS 'TS',
    [Role] NVARCHAR(20) NOT NULL CHECK ([Role] IN ('Admin','Instructor','TA','Student','Guest')),
    C_Role VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (C_Role IN ('C','S','TS')),
    ClearanceLevel INT NOT NULL CHECK (ClearanceLevel BETWEEN 1 AND 4),
    C_ClearanceLevel VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (C_ClearanceLevel IN ('C','S','TS')),
    TC VARCHAR(2) NOT NULL DEFAULT 'TS' CHECK (TC = dbo.fn_TableClass('USERS'))
);
CREATE TABLE dbo.STUDENT (
    StudentID VARBINARY(256) PRIMARY KEY, 
	C_StudentID AS 'C',
    FullName NVARCHAR(100) NOT NULL, 
	C_FullName AS 'C',
    Email NVARCHAR(100) NOT NULL, 
	C_Email AS 'C',
    Phone VARBINARY(256), 
	C_Phone AS 'C',
    DOB DATE, 
	C_DOB AS 'C',
    Department NVARCHAR(50),
    C_Department VARCHAR(2) NOT NULL DEFAULT 'U' CHECK (C_Department IN ('U','C')),
    ClearanceLevel INT NOT NULL CHECK (ClearanceLevel BETWEEN 1 AND 4), 
	C_ClearanceLevel AS 'C',
    Username VARBINARY(256) NOT NULL UNIQUE REFERENCES dbo.USERS(Username), 
	C_Username AS 'C',
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('STUDENT'))
);
CREATE TABLE dbo.INSTRUCTOR (
    InstructorID INT IDENTITY PRIMARY KEY, 
	C_InstructorID AS 'C',
    FullName NVARCHAR(100) NOT NULL, 
	C_FullName AS 'C',
    Email NVARCHAR(100) NOT NULL, 
	C_Email AS 'C',
    ClearanceLevel INT NOT NULL CHECK (ClearanceLevel BETWEEN 1 AND 4), 
	C_ClearanceLevel AS 'C',
    Username VARBINARY(256) NOT NULL UNIQUE REFERENCES dbo.USERS(Username), 
	C_Username AS 'C',
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('INSTRUCTOR'))
);
CREATE TABLE dbo.TA (
    TAID INT IDENTITY PRIMARY KEY, 
	C_TAID AS 'C',
    FullName NVARCHAR(100) NOT NULL, 
	C_FullName AS 'C',
    Email NVARCHAR(100) NOT NULL, 
	C_Email AS 'C',
    ClearanceLevel INT NOT NULL CHECK (ClearanceLevel BETWEEN 1 AND 4), C_ClearanceLevel AS 'C',
    Username VARBINARY(256) NOT NULL UNIQUE REFERENCES dbo.USERS(Username), C_Username AS 'C',
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('TA'))
);
CREATE TABLE dbo.ADMIN_PROFILE (
    Username VARBINARY(256) PRIMARY KEY REFERENCES dbo.USERS(Username), 
	C_Username AS 'C',
    FullName NVARCHAR(100) NOT NULL, 
	C_FullName AS 'C',
    Email NVARCHAR(100) NOT NULL, 
	C_Email AS 'C',
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('ADMIN_PROFILE'))
);
CREATE TABLE dbo.COURSE (
    CourseID INT PRIMARY KEY, C_CourseID AS 'U',
    CourseName NVARCHAR(100) NOT NULL, C_CourseName AS 'U',
    Description NVARCHAR(MAX), C_Description AS 'U',
    PublicInfo NVARCHAR(MAX), C_PublicInfo AS 'U',
    TC VARCHAR(2) NOT NULL DEFAULT 'U' CHECK (TC = dbo.fn_TableClass('COURSE'))
);
CREATE TABLE dbo.STUDENT_COURSES (
    StudentID VARBINARY(256) REFERENCES dbo.STUDENT(StudentID), C_StudentID AS 'C',
    CourseID INT REFERENCES dbo.COURSE(CourseID),
    C_CourseID VARCHAR(2) NOT NULL DEFAULT 'U' CHECK (C_CourseID IN ('U','C')),
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('STUDENT_COURSES')),
    PRIMARY KEY (StudentID, CourseID)
);
CREATE TABLE dbo.COURSE_TAS (
    TAID INT REFERENCES dbo.TA(TAID), 
	C_TAID AS 'C',
    CourseID INT REFERENCES dbo.COURSE(CourseID),
    C_CourseID VARCHAR(2) NOT NULL DEFAULT 'U' CHECK (C_CourseID IN ('U','C')),
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('COURSE_TAS')),
    PRIMARY KEY (TAID, CourseID)
);
CREATE TABLE dbo.GRADES (
    GradeID INT IDENTITY PRIMARY KEY, 
	C_GradeID AS 'S',
    StudentID VARBINARY(256) NOT NULL,
    C_StudentID VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (C_StudentID IN ('C','S')),
    CourseID INT NOT NULL,
    C_CourseID AS 'S',
    GradeValue VARBINARY(256) NOT NULL, 
	C_GradeValue AS 'S',
    DateEntered DATETIME NOT NULL DEFAULT GETDATE(), 
	C_DateEntered AS 'S',
    IsPublished BIT NOT NULL DEFAULT 0, 
	C_IsPublished AS 'S',
    TC VARCHAR(2) NOT NULL DEFAULT 'S' CHECK (TC = dbo.fn_TableClass('GRADES')),
    UNIQUE (StudentID, CourseID),
    FOREIGN KEY (StudentID, CourseID) REFERENCES dbo.STUDENT_COURSES(StudentID, CourseID)
);
CREATE TABLE dbo.ATTENDANCE (
    AttendanceID INT IDENTITY PRIMARY KEY, 
	C_AttendanceID AS 'S',
    StudentID VARBINARY(256) NOT NULL,
    C_StudentID VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (C_StudentID IN ('C','S')),
    CourseID INT NOT NULL,
    C_CourseID VARCHAR(2) NOT NULL DEFAULT 'U' CHECK (C_CourseID IN ('U','C','S')),
    [Status] BIT NOT NULL, 
	C_Status AS 'S',
    DateRecorded DATETIME NOT NULL DEFAULT GETDATE(), 
	C_DateRecorded AS 'S',
    TC VARCHAR(2) NOT NULL DEFAULT 'S' CHECK (TC = dbo.fn_TableClass('ATTENDANCE')),
    FOREIGN KEY (StudentID, CourseID) REFERENCES dbo.STUDENT_COURSES(StudentID, CourseID)
);
CREATE TABLE dbo.ROLE_REQUESTS (
    RequestID INT IDENTITY PRIMARY KEY, 
	C_RequestID AS 'C',
    Username VARBINARY(256) NOT NULL REFERENCES dbo.USERS(Username), 
	C_Username AS 'C',
    CurrentRole NVARCHAR(20) NOT NULL, 
	C_CurrentRole AS 'C',
    RequestedRole NVARCHAR(20) NOT NULL, 
	C_RequestedRole AS 'C',
    Reason NVARCHAR(250) NOT NULL CHECK (LEN(Reason) > 0), 
	C_Reason AS 'C',
    Comments NVARCHAR(250), 
	C_Comments AS 'C',
    [Status] VARCHAR(10) NOT NULL DEFAULT 'Pending' CHECK ([Status] IN ('Pending','Approved','Denied')), 
	C_Status AS 'C',
    DateSubmitted DATETIME NOT NULL DEFAULT GETDATE(), 
	C_DateSubmitted AS 'C',
    TC VARCHAR(2) NOT NULL DEFAULT 'C' CHECK (TC = dbo.fn_TableClass('ROLE_REQUESTS')),
    CHECK ((CurrentRole = 'Student' AND RequestedRole = 'TA')
        OR (CurrentRole = 'TA' AND RequestedRole = 'Instructor'))
);
GO

-- PART 4: INSERT SAMPLE DATA
OPEN SYMMETRIC KEY TableEncKey 
DECRYPTION BY CERTIFICATE TableEncCert;
-- Demo accounts. Each password uses a different random salt.
DECLARE @K UNIQUEIDENTIFIER = Key_GUID('TableEncKey');

DECLARE 
	@Admin BINARY(16)=CRYPT_GEN_RANDOM(16), 
	@Teacher BINARY(16)=CRYPT_GEN_RANDOM(16),
    @Tutor BINARY(16)=CRYPT_GEN_RANDOM(16),
	@Guest BINARY(16)=CRYPT_GEN_RANDOM(16),
    @Sara BINARY(16)=CRYPT_GEN_RANDOM(16), 
	@Omar BINARY(16)=CRYPT_GEN_RANDOM(16), 
	@Mona BINARY(16)=CRYPT_GEN_RANDOM(16);

INSERT INTO dbo.USERS (Username,[Password],[Role],ClearanceLevel) 
VALUES
(EncryptByKey(@K,N'admin'), EncryptByKey(@K,@Admin+ HASHBYTES('SHA2_256',@Admin+CONVERT(VARBINARY(MAX),N'$(SRMS_ADMIN)')))        ,'Admin',4),

(EncryptByKey(@K,N'instructor'), 
EncryptByKey(@K,@Teacher+HASHBYTES('SHA2_256',@Teacher+CONVERT(VARBINARY(MAX),N'$(SRMS_INSTRUCTOR)')))      ,'Instructor',3),

(EncryptByKey(@K,N'ta'),
 EncryptByKey(@K,@Tutor+HASHBYTES('SHA2_256',@Tutor+CONVERT(VARBINARY(MAX),N'$(SRMS_TA)')))           ,'TA',3),

(EncryptByKey(@K,N'student1'),
 EncryptByKey(@K,@Sara+HASHBYTES('SHA2_256',@Sara+CONVERT(VARBINARY(MAX),N'$(SRMS_STUDENT1)')))              ,'Student',3),

(EncryptByKey(@K,N'student2'),
 EncryptByKey(@K,@Omar+HASHBYTES('SHA2_256',@Omar+CONVERT(VARBINARY(MAX),N'$(SRMS_STUDENT2)')))              ,'Student',3),

(EncryptByKey(@K,N'student3'),
 EncryptByKey(@K,@Mona+HASHBYTES('SHA2_256',@Mona+CONVERT(VARBINARY(MAX),N'$(SRMS_STUDENT3)')))              ,'Student',3),

(EncryptByKey(@K,N'guest1'),
 EncryptByKey(@K,@Guest+HASHBYTES('SHA2_256',@Guest+CONVERT(VARBINARY(MAX),N'$(SRMS_GUEST)'))),'Guest',1);


-- Copy each encrypted foreign key from its parent.
INSERT INTO dbo.ADMIN_PROFILE (Username, FullName, Email)
SELECT Username, 'Example User 1', 'user1@example.invalid' 
FROM dbo.USERS 
WHERE [Role] = 'Admin';


INSERT INTO dbo.INSTRUCTOR (FullName, Email, ClearanceLevel, Username)
SELECT 'Example User 2', 'user2@example.invalid', ClearanceLevel, Username 
FROM dbo.USERS 
WHERE [Role] = 'Instructor';


INSERT INTO dbo.TA (FullName, Email, ClearanceLevel, Username)
SELECT 'Example User 3', 'user3@example.invalid', ClearanceLevel, Username 
FROM dbo.USERS 
WHERE [Role] = 'TA';


INSERT INTO dbo.STUDENT (StudentID, FullName, Email, Phone, DOB, Department, ClearanceLevel, Username)
SELECT EncryptByKey(@K, '101'), 'Example User 4', 'user4@example.invalid', EncryptByKey(@K, N'00000000001'),'20000101', 'CS', ClearanceLevel, Username
FROM dbo.USERS 
WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = 'student1';


INSERT INTO dbo.STUDENT (StudentID, FullName, Email, Phone, DOB, Department, ClearanceLevel, Username)
SELECT EncryptByKey(@K, '102'), 'Example User 5', 'user5@example.invalid', EncryptByKey(@K, N'00000000002'),'20000101', 'CS', ClearanceLevel, Username
FROM dbo.USERS 
WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = 'student2';


INSERT INTO dbo.STUDENT (StudentID, FullName, Email, Phone, DOB, Department, ClearanceLevel, Username)
SELECT EncryptByKey(@K, '103'), 'Example User 6', 'user6@example.invalid', EncryptByKey(@K, N'00000000003'),
       '20000101', 'CS', ClearanceLevel, Username
FROM dbo.USERS WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = 'student3';



INSERT INTO dbo.COURSE (CourseID, CourseName, Description, PublicInfo) VALUES
(1, 'Database Security', 'Database Security Course', 'Public Info'),
(2, 'Machine Learning', 'Machine Learning Course', 'Public Info');

INSERT INTO dbo.COURSE_TAS (TAID, CourseID) VALUES (1, 1);
DECLARE @S1 VARBINARY(256), @S2 VARBINARY(256), @S3 VARBINARY(256);
SELECT @S1 = StudentID FROM dbo.STUDENT WHERE FullName = 'Example User 4';
SELECT @S2 = StudentID FROM dbo.STUDENT WHERE FullName = 'Example User 5';
SELECT @S3 = StudentID FROM dbo.STUDENT WHERE FullName = 'Example User 6';

INSERT INTO dbo.STUDENT_COURSES (StudentID, CourseID) VALUES (@S1,1), (@S2,1), (@S3,1), (@S1,2), (@S2,2);

INSERT INTO dbo.GRADES (StudentID, CourseID, GradeValue, DateEntered, IsPublished) 
VALUES
(@S2,1,EncryptByKey(@K,'80'),GETDATE(),1),
(@S3,1,EncryptByKey(@K,'70'),GETDATE(),1),
(@S2,2,EncryptByKey(@K,'85'),GETDATE(),0);

INSERT INTO dbo.ATTENDANCE (StudentID, CourseID, [Status], DateRecorded) 
VALUES
(@S1,1,1,GETDATE()), (@S2,1,0,GETDATE()), (@S3,1,1,GETDATE()), (@S1,2,1,GETDATE());

INSERT INTO dbo.ROLE_REQUESTS (Username, CurrentRole, RequestedRole, Reason, Comments, DateSubmitted)
SELECT Username, [Role], 'TA', 'Help in labs', 'Available Sunday', GETDATE()
FROM dbo.USERS WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = 'student2';
CLOSE SYMMETRIC KEY TableEncKey;
GO




----------------------------------------------------------------------------------------------------------------------------------




-- PART 5: SECURITY FUNCTIONS
CREATE FUNCTION dbo.fn_CanRead (@UserClearance INT, @DataClassification INT)
RETURNS BIT AS BEGIN
    RETURN CASE WHEN @DataClassification BETWEEN 1 AND @UserClearance
                AND @UserClearance <= 4 THEN 1 ELSE 0 END;
END;
GO
CREATE FUNCTION dbo.fn_CanFlow (@SourceLevel INT, @DestinationLevel INT)
RETURNS BIT AS BEGIN
    RETURN CASE WHEN @SourceLevel BETWEEN 1 AND @DestinationLevel
                AND @DestinationLevel <= 4 THEN 1 ELSE 0 END;
END;
GO

-- PART 6: ACCESS CONTROL
CREATE ROLE Role_Admin;
CREATE ROLE Role_Instructor;
CREATE ROLE Role_TA;
CREATE ROLE Role_Student;
CREATE ROLE Role_Guest;
-- One test principal per role. No server logins or per-student accounts.
CREATE USER Demo_Admin WITHOUT LOGIN; ALTER ROLE Role_Admin ADD MEMBER Demo_Admin;
CREATE USER Demo_Instructor WITHOUT LOGIN; ALTER ROLE Role_Instructor ADD MEMBER Demo_Instructor;
CREATE USER Demo_TA WITHOUT LOGIN; ALTER ROLE Role_TA ADD MEMBER Demo_TA;
CREATE USER Demo_Student WITHOUT LOGIN; ALTER ROLE Role_Student ADD MEMBER Demo_Student;
CREATE USER Demo_Guest WITHOUT LOGIN; ALTER ROLE Role_Guest ADD MEMBER Demo_Guest;
-- Only procedures are exposed. Object grants follow procedure creation.
DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dbo
TO Role_Admin, Role_Instructor, Role_TA, Role_Student, Role_Guest;
GO

-- PART 7: INFERENCE CONTROL
-- Aggregate first. Callers cannot filter out a student before aggregation.
CREATE VIEW dbo.SafeAverage AS
SELECT CourseID, COUNT(DISTINCT StudentID) AS n,
       AVG(CONVERT(DECIMAL(5,2), CONVERT(VARCHAR(20), DecryptByKey(GradeValue)))) AS avg_grade
FROM dbo.GRADES
WHERE dbo.fn_SecurityLevel(TC) <= 3
GROUP BY CourseID
HAVING COUNT(DISTINCT StudentID) >= 3
   AND COUNT(*) = SUM(CONVERT(INT, IsPublished)); -- No partial releases
GO
CREATE VIEW dbo.TARestricted AS
SELECT t.Username, a.CourseID, a.n, a.avg_grade
FROM dbo.SafeAverage a
JOIN dbo.COURSE_TAS c ON c.CourseID = a.CourseID
JOIN dbo.TA t ON t.TAID = c.TAID;
GO
CREATE VIEW dbo.StudentRestricted AS
SELECT s.Username, a.CourseID, a.n, a.avg_grade
FROM dbo.SafeAverage a
JOIN dbo.STUDENT_COURSES c ON c.CourseID = a.CourseID
JOIN dbo.STUDENT s ON s.StudentID = c.StudentID;
GO

-- PART 8: FLOW CONTROL AND NO WRITE DOWN
-- Each write uses its active clearance. The active level cannot exceed the account level.
-- The source label must also allow the transfer, even when the caller selects a lower level.
CREATE PROC dbo.CheckFlow @Clearance INT, @SourceClass VARCHAR(2), @Destination SYSNAME
WITH EXECUTE AS OWNER AS
    SET NOCOUNT ON;
    DECLARE @SourceLevel INT = dbo.fn_SecurityLevel(@SourceClass),
            @DestinationLevel INT = dbo.fn_SecurityLevel(dbo.fn_TableClass(@Destination));
    IF @SourceLevel = 0 OR @DestinationLevel = 0 OR @Clearance IS NULL OR @Clearance NOT BETWEEN 1 AND 4
        THROW 50013, 'Invalid classification or clearance.', 1;
    IF dbo.fn_CanFlow(@SourceLevel, @DestinationLevel) = 0
        THROW 50011, 'Downward data flow is not allowed.', 1;
    IF dbo.fn_CanRead(@Clearance, @SourceLevel) = 0
        THROW 50002, 'No Read Up: source exceeds active clearance.', 1;
    IF @Clearance > @DestinationLevel
        THROW 50016, 'No Write Down: active clearance exceeds the destination.', 1;
GO
DENY EXECUTE ON dbo.CheckFlow TO Role_Admin, Role_Instructor, Role_TA, Role_Student, Role_Guest;
-- No public write endpoint. Even staff cannot publish private data to COURSE.
DENY UPDATE ON dbo.COURSE TO Role_Admin, Role_Instructor, Role_TA, Role_Student, Role_Guest;
-- The GUI must restrict export, print and clipboard actions.
GO

-- PART 9: MULTILEVEL SECURITY
-- U: courses. C: profiles, registrations, assignments and requests.
-- S: attendance and grades. TS: authentication. Internal views only.
-- TC limits rows. C_ labels control the projected fields.
CREATE VIEW dbo.PublicView AS
SELECT CourseID, CourseName,
       CASE WHEN dbo.fn_SecurityLevel(C_Description) <= 1 THEN Description END AS Description,
       CASE WHEN dbo.fn_SecurityLevel(C_PublicInfo) <= 1 THEN PublicInfo END AS PublicInfo,
       TC AS SecurityLevel
FROM dbo.COURSE WHERE dbo.fn_SecurityLevel(TC) <= 1;
GO
CREATE VIEW dbo.ConfidentialView AS
SELECT Username, FullName,
       CASE WHEN dbo.fn_SecurityLevel(C_Email) <= 2 THEN Email END AS Email,
       [Role], TC AS SecurityLevel
FROM (
    SELECT Username, FullName, Email, C_Email, 'Admin' AS [Role], TC FROM dbo.ADMIN_PROFILE
    UNION ALL SELECT Username, FullName, Email, C_Email, 'Instructor', TC FROM dbo.INSTRUCTOR
    UNION ALL SELECT Username, FullName, Email, C_Email, 'TA', TC FROM dbo.TA
    UNION ALL SELECT Username, FullName, Email, C_Email, 'Student', TC FROM dbo.STUDENT
) AS Profiles
WHERE dbo.fn_SecurityLevel(TC) <= 2;
GO
CREATE VIEW dbo.SecretView AS
SELECT a.AttendanceID, s.Username, s.StudentID, a.CourseID,
       CASE WHEN dbo.fn_SecurityLevel(a.C_Status) <= 3 THEN a.[Status] END AS [Status],
       a.DateRecorded, a.TC AS SecurityLevel
FROM dbo.ATTENDANCE a JOIN dbo.STUDENT s ON s.StudentID = a.StudentID
WHERE dbo.fn_SecurityLevel(a.TC) <= 3 AND dbo.fn_SecurityLevel(s.TC) <= 3;
GO
CREATE VIEW dbo.TopSecretView AS
SELECT Username, [Password], [Role], ClearanceLevel, TC AS SecurityLevel
FROM dbo.USERS WHERE dbo.fn_SecurityLevel(TC) = 4;
GO









-- PART 10: STORED PROCEDURES
-- Private helper. Login does not establish a session. Verify every call.
CREATE PROC dbo.CheckAccess @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @Allowed VARCHAR(60), @ReadTable SYSNAME,
    @Me VARBINARY(256) = NULL OUTPUT, @Role NVARCHAR(20) = NULL OUTPUT,
    @Clearance INT = NULL OUTPUT, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    SET NOCOUNT ON;
    SET @Me = NULL;
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT @Me = Username, @Role = [Role], @Clearance = ClearanceLevel
    FROM dbo.TopSecretView
    CROSS APPLY (SELECT DecryptByKey([Password]) AS Packed) p
    WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = @Username
      AND SUBSTRING(Packed,17,32) = HASHBYTES('SHA2_256',
          SUBSTRING(Packed,1,16) + CONVERT(VARBINARY(MAX), @Password));
    CLOSE SYMMETRIC KEY TableEncKey;
    IF @Me IS NULL THROW 50001, 'Invalid username or password.', 1;
    IF @ReadTable = 'PROFILE'
        SET @ReadTable = CASE @Role WHEN 'Admin' THEN 'ADMIN_PROFILE' ELSE UPPER(@Role) END;
    DECLARE @Required INT = CASE WHEN @ReadTable = 'LOGIN' THEN 1
        ELSE dbo.fn_SecurityLevel(dbo.fn_TableClass(@ReadTable)) END;
    IF CHARINDEX(',' + @Role + ',', ',' + @Allowed + ',') = 0
       OR dbo.fn_CanRead(@Clearance, @Required) = 0
        THROW 50002, 'Access denied.', 1;
    IF @ActiveLevel IS NOT NULL
    BEGIN
        IF @ActiveLevel NOT BETWEEN 1 AND @Clearance
            THROW 50002, 'Active clearance exceeds the account clearance or is invalid.', 1;
        SET @Clearance = @ActiveLevel;
    END;
    -- Personal SQL user names must follow srms_<username>.
    IF EXISTS (SELECT 1 FROM sys.database_principals
               WHERE sid = SUSER_SID(ORIGINAL_LOGIN()) AND name LIKE 'srms[_]%'
                 AND name <> 'srms_' + @Username)
        THROW 50002, 'Access denied.', 1;
GO

CREATE PROC dbo.Login @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    DECLARE @Role NVARCHAR(20), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password,'Admin,Instructor,TA,Student,Guest','LOGIN',DEFAULT,@Role OUT,@Clearance OUT;
    SELECT @Role AS [Role], @Clearance AS ClearanceLevel;
GO

CREATE PROC dbo.GetProfile @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20);
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA,Student', 'PROFILE', @Me OUT, @Role OUT;
    IF @Role = 'Student'
    BEGIN
        OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
        SELECT CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(StudentID))) AS StudentID,
               FullName, Email, CONVERT(NVARCHAR(20), DecryptByKey(Phone)) AS Phone,
               DOB, Department, ClearanceLevel
        FROM dbo.STUDENT WHERE Username = @Me AND dbo.fn_SecurityLevel(TC) <= 2;
        CLOSE SYMMETRIC KEY TableEncKey;
    END
    ELSE
        SELECT FullName, Email FROM dbo.ConfidentialView
        WHERE Username = @Me AND [Role] = @Role;
GO

CREATE PROC dbo.UpdateProfile @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @FullName NVARCHAR(100), @Email NVARCHAR(100), @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA', 'PROFILE', @Me OUT, @Role OUT, @Clearance OUT, @ActiveLevel=@ActiveLevel;
    DECLARE @Profile SYSNAME = CASE @Role WHEN 'Admin' THEN 'ADMIN_PROFILE' ELSE UPPER(@Role) END;
    EXEC dbo.CheckFlow @Clearance, 'C', @Profile;
    IF @Role = 'Admin' UPDATE dbo.ADMIN_PROFILE SET FullName = @FullName, Email = @Email WHERE Username = @Me;
    ELSE IF @Role = 'Instructor' UPDATE dbo.INSTRUCTOR SET FullName = @FullName, Email = @Email WHERE Username = @Me;
    ELSE UPDATE dbo.TA SET FullName = @FullName, Email = @Email WHERE Username = @Me;
GO

CREATE PROC dbo.GetUsers @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    EXEC dbo.CheckAccess @Username,@Password, 'Admin', 'USERS';
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT CONVERT(NVARCHAR(50), DecryptByKey(Username)) AS Username, [Role], ClearanceLevel
    FROM dbo.TopSecretView;
    CLOSE SYMMETRIC KEY TableEncKey;
GO

CREATE PROC dbo.CreateUser @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @NewUsername NVARCHAR(50), @NewPassword NVARCHAR(MAX), @NewRole NVARCHAR(20),
    @FullName NVARCHAR(100) = NULL, @Email NVARCHAR(100) = NULL,
    @StudentID INT = NULL, @Phone NVARCHAR(20) = NULL,
    @DOB DATE = NULL, @Department NVARCHAR(50) = NULL, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    SET XACT_ABORT ON;
    DECLARE @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin', 'USERS', @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    IF NULLIF(@NewUsername,'') IS NULL OR NULLIF(@NewPassword,'') IS NULL
       OR (@NewRole = 'Student' AND @StudentID IS NULL)
        THROW 50003, 'Missing account details.', 1;
    DECLARE @Key VARBINARY(256), @Salt VARBINARY(16) = CRYPT_GEN_RANDOM(16),
            @ID VARBINARY(256), @Tel VARBINARY(256), @Hash VARBINARY(256);
    DECLARE @Level INT = CASE @NewRole WHEN 'Admin' THEN 4 WHEN 'Guest' THEN 1 ELSE 3 END;
    BEGIN TRY
        BEGIN TRANSACTION;
        OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
        IF EXISTS (SELECT 1 FROM dbo.USERS WITH (UPDLOCK,HOLDLOCK)
                   WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = @NewUsername)
           OR EXISTS (SELECT 1 FROM dbo.STUDENT WITH (UPDLOCK,HOLDLOCK)
                      WHERE CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(StudentID))) = @StudentID)
        BEGIN
            CLOSE SYMMETRIC KEY TableEncKey;
            THROW 50004, 'Duplicate username or student ID.', 1;
        END
        SET @Key = EncryptByKey(Key_GUID('TableEncKey'), @NewUsername);
        SET @Hash = EncryptByKey(Key_GUID('TableEncKey'),
            @Salt + HASHBYTES('SHA2_256', @Salt + CONVERT(VARBINARY(MAX), @NewPassword)));
        SET @ID = EncryptByKey(Key_GUID('TableEncKey'), CONVERT(VARCHAR(11), @StudentID));
        SET @Tel = EncryptByKey(Key_GUID('TableEncKey'), @Phone);
        CLOSE SYMMETRIC KEY TableEncKey;
        -- The entered account details are written up to the protected authentication table.
        EXEC dbo.CheckFlow @Clearance, 'C', 'USERS';
        INSERT INTO dbo.USERS (Username, [Password], [Role], ClearanceLevel) VALUES (@Key, @Hash, @NewRole, @Level);
        IF @NewRole <> 'Guest'
        BEGIN
            DECLARE @Profile SYSNAME = CASE @NewRole WHEN 'Admin' THEN 'ADMIN_PROFILE' ELSE UPPER(@NewRole) END;
            EXEC dbo.CheckFlow @Clearance, 'C', @Profile;
        END
        IF @NewRole = 'Admin'
            INSERT INTO dbo.ADMIN_PROFILE (Username, FullName, Email) VALUES (@Key, @FullName, @Email);
        IF @NewRole = 'Instructor'
            INSERT INTO dbo.INSTRUCTOR (FullName, Email, ClearanceLevel, Username) VALUES (@FullName, @Email, @Level, @Key);
        IF @NewRole = 'TA'
            INSERT INTO dbo.TA (FullName, Email, ClearanceLevel, Username) VALUES (@FullName, @Email, @Level, @Key);
        IF @NewRole = 'Student'
            INSERT INTO dbo.STUDENT (StudentID,FullName,Email,Phone,DOB,Department,ClearanceLevel,Username)
            VALUES (@ID,@FullName,@Email,@Tel,@DOB,@Department,@Level,@Key);
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        IF EXISTS (SELECT 1 FROM sys.openkeys WHERE key_name='TableEncKey') CLOSE SYMMETRIC KEY TableEncKey;
        THROW;
    END CATCH;
GO

CREATE PROC dbo.ChangeUserRole @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @Target NVARCHAR(50), @NewRole NVARCHAR(20),
    @FullName NVARCHAR(100) = NULL, @Email NVARCHAR(100) = NULL,
    @StudentID INT = NULL, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    SET XACT_ABORT ON;
    DECLARE @Me VARBINARY(256), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin', 'USERS', @Me OUT, @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    DECLARE @Key VARBINARY(256), @OldRole NVARCHAR(20), @ID VARBINARY(256),
            @RefClass VARCHAR(2), @RoleClass VARCHAR(2);
    DECLARE @Level INT = CASE @NewRole WHEN 'Admin' THEN 4 WHEN 'Guest' THEN 1 ELSE 3 END;
    BEGIN TRY
        BEGIN TRANSACTION;
        OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
        SELECT @Key = Username, @OldRole = [Role], @RefClass = C_Username, @RoleClass = C_Role
        FROM dbo.USERS WITH (UPDLOCK,HOLDLOCK)
        WHERE CONVERT(NVARCHAR(50), DecryptByKey(Username)) = @Target;
        IF @NewRole = 'Student' AND @StudentID IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM dbo.STUDENT WITH (UPDLOCK,HOLDLOCK)
                           WHERE CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(StudentID))) = @StudentID)
            SET @ID = EncryptByKey(Key_GUID('TableEncKey'), CONVERT(VARCHAR(11), @StudentID));
        CLOSE SYMMETRIC KEY TableEncKey;
        IF @Key IS NULL OR @Key = @Me OR @OldRole = @NewRole OR @NewRole IS NULL
           OR @NewRole NOT IN ('Admin','Instructor','TA','Student','Guest')
            THROW 50005, 'Invalid role change.', 1;
        IF dbo.fn_CanRead(@Clearance, dbo.fn_SecurityLevel(@RefClass)) = 0
           OR dbo.fn_CanRead(@Clearance, dbo.fn_SecurityLevel(@RoleClass)) = 0
            THROW 50002, 'No Read Up: account metadata exceeds active clearance.', 1;
        DECLARE @ProfileClass VARCHAR(2) = 'C';
        SELECT @FullName = FullName, @Email = Email, @ProfileClass = SecurityLevel
        FROM dbo.ConfidentialView WHERE Username = @Key AND [Role] = @OldRole;
        IF @NewRole <> 'Guest'
        BEGIN
            DECLARE @Dest SYSNAME = CASE @NewRole WHEN 'Admin' THEN 'ADMIN_PROFILE' ELSE UPPER(@NewRole) END;
            EXEC dbo.CheckFlow @Clearance, @RefClass, @Dest;
            EXEC dbo.CheckFlow @Clearance, @ProfileClass, @Dest;
        END
        -- Keep historical student records. Only the active role can use a profile.
        IF @NewRole = 'TA' AND NOT EXISTS (SELECT 1 FROM dbo.TA WHERE Username = @Key)
            INSERT INTO dbo.TA (FullName, Email, ClearanceLevel, Username) VALUES (@FullName,@Email,@Level,@Key);
        IF @NewRole = 'Instructor' AND NOT EXISTS (SELECT 1 FROM dbo.INSTRUCTOR WHERE Username = @Key)
            INSERT INTO dbo.INSTRUCTOR (FullName, Email, ClearanceLevel, Username) VALUES (@FullName,@Email,@Level,@Key);
        IF @NewRole = 'Admin' AND NOT EXISTS (SELECT 1 FROM dbo.ADMIN_PROFILE WHERE Username = @Key)
            INSERT INTO dbo.ADMIN_PROFILE (Username, FullName, Email) VALUES (@Key,@FullName,@Email);
        IF @NewRole = 'Student' AND NOT EXISTS (SELECT 1 FROM dbo.STUDENT WHERE Username = @Key)
        BEGIN
            IF @ID IS NULL THROW 50006, 'Supply a new student ID.', 1;
            INSERT INTO dbo.STUDENT (StudentID,FullName,Email,Phone,DOB,Department,ClearanceLevel,Username)
            VALUES (@ID,@FullName,@Email,NULL,NULL,NULL,@Level,@Key);
        END
        IF EXISTS (SELECT 1 FROM dbo.ROLE_REQUESTS WHERE Username = @Key AND [Status] = 'Pending')
        BEGIN
            EXEC dbo.CheckFlow @Clearance, 'C', 'ROLE_REQUESTS';
            UPDATE dbo.ROLE_REQUESTS SET [Status] = 'Denied'
            WHERE Username = @Key AND [Status] = 'Pending';
        END
        EXEC dbo.CheckFlow @Clearance, 'C', 'USERS';
        UPDATE dbo.USERS SET [Role] = @NewRole, ClearanceLevel = @Level WHERE Username = @Key;
        -- ALTER ROLE needs identifiers. Use only a linked SQL user and quoted role names.
        DECLARE @Member SYSNAME = 'srms_' + @Target;
        IF EXISTS (SELECT 1 FROM sys.database_principals WHERE name = @Member AND type IN ('S','U'))
        BEGIN
            DECLARE @SQL NVARCHAR(1000) =
                N'ALTER ROLE ' + QUOTENAME('Role_' + @OldRole) + N' DROP MEMBER ' + QUOTENAME(@Member)
              + N'; ALTER ROLE ' + QUOTENAME('Role_' + @NewRole) + N' ADD MEMBER ' + QUOTENAME(@Member) + N';';
            EXEC sys.sp_executesql @SQL;
        END
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        IF EXISTS (SELECT 1 FROM sys.openkeys WHERE key_name='TableEncKey') CLOSE SYMMETRIC KEY TableEncKey;
        THROW;
    END CATCH;
GO

CREATE PROC dbo.GetCourses @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA,Student,Guest', 'COURSE';
    SELECT CourseID, CourseName, Description, PublicInfo FROM dbo.PublicView;
GO

CREATE PROC dbo.GetTAStudents @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @CourseID INT
WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256);
    EXEC dbo.CheckAccess @Username,@Password, 'TA', 'STUDENT', @Me OUT;
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(s.StudentID))) AS StudentID, s.FullName, s.Email
    FROM dbo.TA t JOIN dbo.COURSE_TAS c ON t.TAID = c.TAID
    JOIN dbo.STUDENT_COURSES e ON e.CourseID = c.CourseID
    JOIN dbo.STUDENT s ON s.StudentID = e.StudentID
    WHERE t.Username = @Me AND c.CourseID = @CourseID
      AND dbo.fn_SecurityLevel(s.TC) <= 2 AND dbo.fn_SecurityLevel(e.TC) <= 2;
    CLOSE SYMMETRIC KEY TableEncKey;
GO

CREATE PROC dbo.GetGrades @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    DECLARE @Role NVARCHAR(20);
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor', 'GRADES', @Role=@Role OUT;
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT GradeID, CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(StudentID))) AS StudentID,
           CourseID, CONVERT(DECIMAL(5,2), CONVERT(VARCHAR(20), DecryptByKey(GradeValue))) AS GradeValue,
           IsPublished, CASE WHEN @Role = 'Instructor' THEN DateEntered END AS DateEntered
    FROM dbo.GRADES WHERE dbo.fn_SecurityLevel(TC) <= 3;
    CLOSE SYMMETRIC KEY TableEncKey;
GO
-- The authenticated student has no parameter for another student's ID.
CREATE PROC dbo.GetMyPublishedGrades @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256);
    EXEC dbo.CheckAccess @Username,@Password, 'Student', 'GRADES', @Me OUT;
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT g.CourseID, c.CourseName,
           CONVERT(DECIMAL(5,2), CONVERT(VARCHAR(20), DecryptByKey(g.GradeValue))) AS GradeValue
    FROM dbo.GRADES g
    JOIN dbo.STUDENT s ON s.StudentID = g.StudentID
    JOIN dbo.COURSE c ON c.CourseID = g.CourseID
    WHERE s.Username = @Me AND g.IsPublished = 1
      AND dbo.fn_SecurityLevel(g.TC) <= 3 AND dbo.fn_SecurityLevel(g.C_GradeValue) <= 3;
    CLOSE SYMMETRIC KEY TableEncKey;
GO
-- Publish or withdraw a single grade without changing its value or entry date.
CREATE PROC dbo.SetGradePublished @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @GradeID INT, @IsPublished BIT, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor', 'GRADES', @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    EXEC dbo.CheckFlow @Clearance, 'S', 'GRADES';
    UPDATE dbo.GRADES SET IsPublished = @IsPublished WHERE GradeID = @GradeID;
    IF @@ROWCOUNT = 0 THROW 50018, 'Grade not found.', 1;
GO

CREATE PROC dbo.AddGrade @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @StudentID INT, @CourseID INT, @GradeValue DECIMAL(5,2), @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor', 'GRADES', @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    DECLARE @ID VARBINARY(256), @IDClass VARCHAR(2);
    IF @GradeValue IS NULL OR @GradeValue NOT BETWEEN 0 AND 100 THROW 50007, 'Invalid grade.', 1;
    DECLARE @Grade VARBINARY(256);
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SET @Grade = EncryptByKey(Key_GUID('TableEncKey'), CONVERT(VARCHAR(20), @GradeValue));
    SELECT @ID = StudentID, @IDClass = C_StudentID FROM dbo.STUDENT
    WHERE CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(StudentID))) = @StudentID;
    CLOSE SYMMETRIC KEY TableEncKey;
    EXEC dbo.CheckFlow @Clearance, 'S', 'GRADES';
    IF @ID IS NULL THROW 50018, 'Student not found.', 1;
    EXEC dbo.CheckFlow @Clearance, @IDClass, 'GRADES';
    INSERT INTO dbo.GRADES (StudentID,CourseID,GradeValue) VALUES (@ID,@CourseID,@Grade);
GO

CREATE PROC dbo.UpdateGrade @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @GradeID INT, @GradeValue DECIMAL(5,2), @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor', 'GRADES', @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    IF @GradeValue IS NULL OR @GradeValue NOT BETWEEN 0 AND 100 THROW 50007, 'Invalid grade.', 1;
    DECLARE @Grade VARBINARY(256);
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SET @Grade = EncryptByKey(Key_GUID('TableEncKey'), CONVERT(VARCHAR(20), @GradeValue));
    CLOSE SYMMETRIC KEY TableEncKey;
    -- A corrected grade must be released again.
    EXEC dbo.CheckFlow @Clearance, 'S', 'GRADES';
    UPDATE dbo.GRADES SET GradeValue = @Grade, DateEntered = GETDATE(), IsPublished = 0
    WHERE GradeID = @GradeID;
GO

CREATE PROC dbo.GetAttendance @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20);
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA,Student', 'ATTENDANCE', @Me OUT, @Role OUT;
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT a.AttendanceID, CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(a.StudentID))) AS StudentID,
           a.CourseID, a.[Status], a.DateRecorded
    FROM dbo.SecretView a
    WHERE @Role IN ('Admin','Instructor')
       OR (@Role = 'Student' AND a.Username = @Me)
       OR (@Role = 'TA' AND EXISTS (
           SELECT 1 FROM dbo.TA t JOIN dbo.COURSE_TAS c ON t.TAID = c.TAID
           WHERE t.Username = @Me AND c.CourseID = a.CourseID));
    CLOSE SYMMETRIC KEY TableEncKey;
GO

CREATE PROC dbo.AddAttendance @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @StudentID INT, @CourseID INT, @Status BIT, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA', 'ATTENDANCE', @Me OUT, @Role OUT, @Clearance OUT, @ActiveLevel=@ActiveLevel;
    IF @Role = 'TA' AND NOT EXISTS (
        SELECT 1 FROM dbo.TA t JOIN dbo.COURSE_TAS c ON c.TAID = t.TAID
        WHERE t.Username = @Me AND c.CourseID = @CourseID)
        THROW 50002, 'Access denied.', 1;
    DECLARE @ID VARBINARY(256), @IDClass VARCHAR(2);
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT @ID = StudentID, @IDClass = C_StudentID FROM dbo.STUDENT
    WHERE CONVERT(INT, CONVERT(VARCHAR(11), DecryptByKey(StudentID))) = @StudentID;
    CLOSE SYMMETRIC KEY TableEncKey;
    EXEC dbo.CheckFlow @Clearance, 'S', 'ATTENDANCE';
    IF @ID IS NULL THROW 50018, 'Student not found.', 1;
    EXEC dbo.CheckFlow @Clearance, @IDClass, 'ATTENDANCE';
    INSERT INTO dbo.ATTENDANCE (StudentID, CourseID, [Status], DateRecorded) VALUES (@ID,@CourseID,@Status,GETDATE());
GO

CREATE PROC dbo.UpdateAttendance @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @AttendanceID INT, @Status BIT, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA', 'ATTENDANCE', @Me OUT, @Role OUT, @Clearance OUT, @ActiveLevel=@ActiveLevel;
    EXEC dbo.CheckFlow @Clearance, 'S', 'ATTENDANCE';
    UPDATE a SET [Status] = @Status
    FROM dbo.ATTENDANCE a
    WHERE a.AttendanceID = @AttendanceID
      AND (@Role IN ('Admin','Instructor') OR EXISTS (
           SELECT 1 FROM dbo.TA t JOIN dbo.COURSE_TAS c ON c.TAID = t.TAID
           WHERE t.Username = @Me AND c.CourseID = a.CourseID));
    IF @@ROWCOUNT = 0 THROW 50002, 'Attendance missing or access denied.', 1;
GO

CREATE PROC dbo.GetSafeStatistics @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @CourseID INT
WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20);
    EXEC dbo.CheckAccess @Username,@Password, 'Admin,Instructor,TA,Student', 'GRADES', @Me OUT, @Role OUT;
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    IF @Role = 'TA'
        SELECT CourseID,n,avg_grade FROM dbo.TARestricted WHERE Username = @Me AND CourseID = @CourseID;
    ELSE IF @Role = 'Student'
        SELECT CourseID,n,avg_grade FROM dbo.StudentRestricted WHERE Username = @Me AND CourseID = @CourseID;
    ELSE
        SELECT CourseID,n,avg_grade FROM dbo.SafeAverage WHERE CourseID = @CourseID;
    CLOSE SYMMETRIC KEY TableEncKey;
GO

-- PART 11: ROLE REQUEST WORKFLOW
CREATE PROC dbo.SubmitRoleRequest @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @RequestedRole NVARCHAR(20), @Reason NVARCHAR(250), @Comments NVARCHAR(250) = N'', @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    SET XACT_ABORT ON;
    DECLARE @Me VARBINARY(256), @Role NVARCHAR(20), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Student,TA', 'ROLE_REQUESTS', @Me OUT, @Role OUT, @Clearance OUT, @ActiveLevel=@ActiveLevel;
    IF NULLIF(REPLACE(REPLACE(REPLACE(@Reason, CHAR(9), ''), CHAR(10), ''), CHAR(13), ''), N'') IS NULL
        THROW 50015, 'Reason is required.', 1;
    IF @RequestedRole IS NULL OR NOT ((@Role = 'Student' AND @RequestedRole = 'TA')
                                  OR (@Role = 'TA' AND @RequestedRole = 'Instructor'))
        THROW 50008, 'Invalid upgrade.', 1;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @RoleClass VARCHAR(2), @ReferenceClass VARCHAR(2);
        SELECT @RoleClass = C_Role, @ReferenceClass = C_Username FROM dbo.USERS WITH (UPDLOCK,HOLDLOCK)
        WHERE Username = @Me AND [Role] = @Role;
        IF @RoleClass IS NULL THROW 50009, 'Role changed. Sign in again.', 1;
        EXEC dbo.CheckFlow @Clearance, @ReferenceClass, 'ROLE_REQUESTS';
        EXEC dbo.CheckFlow @Clearance, @RoleClass, 'ROLE_REQUESTS';
        EXEC dbo.CheckFlow @Clearance, 'C', 'ROLE_REQUESTS';
        IF EXISTS (SELECT 1 FROM dbo.ROLE_REQUESTS WITH (UPDLOCK,HOLDLOCK)
                   WHERE Username = @Me AND [Status] = 'Pending')
            THROW 50010, 'A pending request already exists.', 1;
        INSERT INTO dbo.ROLE_REQUESTS (Username, CurrentRole, RequestedRole, Reason, Comments, DateSubmitted) VALUES
        (@Me, @Role, @RequestedRole, @Reason, @Comments, GETDATE());
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
GO

CREATE PROC dbo.GetPendingRequests @Username NVARCHAR(50), @Password NVARCHAR(MAX) WITH EXECUTE AS OWNER AS
    EXEC dbo.CheckAccess @Username,@Password, 'Admin', 'ROLE_REQUESTS';
    OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
    SELECT RequestID, CONVERT(NVARCHAR(50), DecryptByKey(Username)) AS Username,
           CurrentRole, RequestedRole, Reason, [Status], Comments, DateSubmitted
    FROM dbo.ROLE_REQUESTS WHERE [Status] = 'Pending' AND dbo.fn_SecurityLevel(TC) <= 2;
    CLOSE SYMMETRIC KEY TableEncKey;
GO

CREATE PROC dbo.ApproveRoleRequest @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @RequestID INT, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    SET XACT_ABORT ON;
    DECLARE @Me VARBINARY(256), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin', 'USERS', @Me OUT, @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    DECLARE @Target NVARCHAR(50), @NewRole NVARCHAR(20), @RequestClass VARCHAR(2);
    BEGIN TRY
        BEGIN TRANSACTION;
        OPEN SYMMETRIC KEY TableEncKey DECRYPTION BY CERTIFICATE TableEncCert;
        SELECT @Target = CONVERT(NVARCHAR(50), DecryptByKey(r.Username)), @NewRole = r.RequestedRole,
               @RequestClass = r.C_RequestedRole
        FROM dbo.ROLE_REQUESTS r WITH (UPDLOCK,HOLDLOCK)
        JOIN dbo.USERS u WITH (UPDLOCK,HOLDLOCK) ON u.Username = r.Username
        WHERE r.RequestID = @RequestID AND r.[Status] = 'Pending'
          AND r.CurrentRole = u.[Role] AND r.Username <> @Me;
        CLOSE SYMMETRIC KEY TableEncKey;
        IF @Target IS NULL THROW 50012, 'No valid pending request.', 1;
        EXEC dbo.CheckFlow @Clearance, 'C', 'ROLE_REQUESTS';
        UPDATE dbo.ROLE_REQUESTS SET [Status] = 'Approved' WHERE RequestID = @RequestID;
        -- The approved role moves upward to the authentication record.
        EXEC dbo.CheckFlow @Clearance, @RequestClass, 'USERS';
        EXEC dbo.ChangeUserRole @Username, @Password, @Target, @NewRole, @ActiveLevel=@ActiveLevel;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        IF EXISTS (SELECT 1 FROM sys.openkeys WHERE key_name='TableEncKey') CLOSE SYMMETRIC KEY TableEncKey;
        THROW;
    END CATCH;
GO

CREATE PROC dbo.DenyRoleRequest @Username NVARCHAR(50), @Password NVARCHAR(MAX),
    @RequestID INT, @ActiveLevel INT = NULL
WITH EXECUTE AS OWNER AS
    DECLARE @Me VARBINARY(256), @Clearance INT;
    EXEC dbo.CheckAccess @Username,@Password, 'Admin', 'ROLE_REQUESTS', @Me OUT, @Clearance=@Clearance OUT, @ActiveLevel=@ActiveLevel;
    EXEC dbo.CheckFlow @Clearance, 'C', 'ROLE_REQUESTS';
    UPDATE dbo.ROLE_REQUESTS SET [Status] = 'Denied'
    WHERE RequestID = @RequestID AND [Status] = 'Pending' AND Username <> @Me;
    IF @@ROWCOUNT = 0 THROW 50012, 'No valid pending request.', 1;
GO
REVOKE EXECUTE ON dbo.CheckAccess FROM PUBLIC;
DENY EXECUTE ON dbo.CheckAccess TO Role_Admin, Role_Instructor, Role_TA, Role_Student, Role_Guest;
GRANT EXECUTE ON dbo.Login TO Role_Admin, Role_Instructor, Role_TA, Role_Student, Role_Guest;
GRANT EXECUTE ON dbo.GetProfile TO Role_Admin, Role_Instructor, Role_TA, Role_Student;
GRANT EXECUTE ON dbo.UpdateProfile TO Role_Admin, Role_Instructor, Role_TA;
GRANT EXECUTE ON dbo.GetUsers TO Role_Admin;
GRANT EXECUTE ON dbo.CreateUser TO Role_Admin;
GRANT EXECUTE ON dbo.ChangeUserRole TO Role_Admin;
GRANT EXECUTE ON dbo.GetCourses TO Role_Admin, Role_Instructor, Role_TA, Role_Student, Role_Guest;
GRANT EXECUTE ON dbo.GetTAStudents TO Role_TA;
GRANT EXECUTE ON dbo.GetGrades TO Role_Admin, Role_Instructor;
GRANT EXECUTE ON dbo.GetMyPublishedGrades TO Role_Student;
GRANT EXECUTE ON dbo.SetGradePublished TO Role_Admin, Role_Instructor;
DENY EXECUTE ON dbo.SetGradePublished TO Role_TA, Role_Student, Role_Guest;
GRANT EXECUTE ON dbo.AddGrade TO Role_Admin, Role_Instructor;
GRANT EXECUTE ON dbo.UpdateGrade TO Role_Admin, Role_Instructor;
GRANT EXECUTE ON dbo.GetAttendance TO Role_Admin, Role_Instructor, Role_TA, Role_Student;
GRANT EXECUTE ON dbo.AddAttendance TO Role_Admin, Role_Instructor, Role_TA;
GRANT EXECUTE ON dbo.UpdateAttendance TO Role_Admin, Role_Instructor, Role_TA;
GRANT EXECUTE ON dbo.GetSafeStatistics TO Role_Admin, Role_Instructor, Role_TA, Role_Student;
GRANT EXECUTE ON dbo.SubmitRoleRequest TO Role_Student, Role_TA;
GRANT EXECUTE ON dbo.GetPendingRequests TO Role_Admin;
GRANT EXECUTE ON dbo.ApproveRoleRequest TO Role_Admin;
GRANT EXECUTE ON dbo.DenyRoleRequest TO Role_Admin;
DENY EXECUTE ON dbo.GetGrades TO Role_TA, Role_Student, Role_Guest;
DENY EXECUTE ON dbo.UpdateProfile TO Role_Student, Role_Guest;
GO

-- PART 12: TEST CASES (owner, fresh database)
-- Encryption, labels, authentication and SQL permissions.
SELECT Username,[Password],TC FROM dbo.USERS;
SELECT StudentID,GradeValue,C_GradeValue,TC FROM dbo.GRADES;
EXEC dbo.GetGrades 'instructor','$(SRMS_INSTRUCTOR)';
EXEC dbo.GetProfile 'student1','$(SRMS_STUDENT1)';
EXEC dbo.GetCourses 'guest1','$(SRMS_GUEST)';
EXECUTE AS USER = 'Demo_Student';
SELECT HAS_PERMS_BY_NAME('dbo.GetGrades','OBJECT','EXECUTE') AS CanReadAllGrades; -- 0
EXEC dbo.GetMyPublishedGrades 'student1','$(SRMS_STUDENT1)'; -- 90 only
EXEC dbo.GetAttendance 'student1','$(SRMS_STUDENT1)';
BEGIN TRY
    EXEC dbo.GetGrades 'student1','$(SRMS_STUDENT1)';
    THROW 50017,'Student accessed the grade list.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 229 THROW;
    PRINT 'PASS: SQL role denied the grade list.';
END CATCH;
REVERT;
EXEC dbo.GetSafeStatistics 'student1','$(SRMS_STUDENT1)',1; -- 3 students, average 80
BEGIN TRAN;
EXEC dbo.SetGradePublished 'instructor','$(SRMS_INSTRUCTOR)',4,1;
EXEC dbo.SetGradePublished 'instructor','$(SRMS_INSTRUCTOR)',5,1;
EXEC dbo.GetSafeStatistics 'student1','$(SRMS_STUDENT1)',2; -- only 2 students: no row
EXEC dbo.GetMyPublishedGrades 'student1','$(SRMS_STUDENT1)'; -- 90 and 95
ROLLBACK;
SELECT dbo.fn_CanRead(3,3) AS Allowed, dbo.fn_CanRead(1,3) AS Blocked;
SELECT dbo.fn_CanFlow(2,3) AS Allowed, dbo.fn_CanFlow(4,3) AS TS_to_S,
       dbo.fn_CanFlow(4,2) AS TS_to_C, dbo.fn_CanFlow(4,1) AS TS_to_U,
       dbo.fn_CanFlow(3,2) AS S_to_C, dbo.fn_CanFlow(3,1) AS S_to_U;
GO
-- STRICT uses the authenticated clearance, even for Admin.
BEGIN TRY
    EXEC dbo.UpdateGrade 'admin','$(SRMS_ADMIN)',1,12;
    THROW 50017,'Unexpected Admin write.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 50016 THROW;
    PRINT 'PASS: STRICT blocked Admin (4) writing grades (3).';
END CATCH;
GO
-- Selecting a lower active level cannot let a caller copy higher-classified data.
-- Undo the fixture after the test.
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.USERS SET C_Role='S' WHERE [Role]='Student';
    EXEC dbo.SubmitRoleRequest 'student1','$(SRMS_STUDENT1)','TA','Lab', @ActiveLevel=2;
    THROW 50017,'Unexpected downgrade.',1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    IF ERROR_NUMBER() <> 50011 THROW;
    PRINT 'PASS: STRICT blocked a Secret role copied into a Confidential request.';
END CATCH;
GO
BEGIN TRAN;
EXEC dbo.UpdateGrade 'admin','$(SRMS_ADMIN)',1,92, @ActiveLevel=3;
EXEC dbo.UpdateAttendance 'admin','$(SRMS_ADMIN)',1,0, @ActiveLevel=3;
EXEC dbo.UpdateProfile 'instructor','$(SRMS_INSTRUCTOR)',N'Example User 2','user2@example.invalid', @ActiveLevel=2;
EXEC dbo.SubmitRoleRequest 'student1','$(SRMS_STUDENT1)','TA','Lab','Monday', @ActiveLevel=2;
EXEC dbo.GetPendingRequests 'admin','$(SRMS_ADMIN)';
DECLARE @Request INT = (SELECT MAX(RequestID) FROM dbo.ROLE_REQUESTS);
EXEC dbo.Login 'student1','$(SRMS_STUDENT1)'; -- Student
EXEC dbo.ApproveRoleRequest 'admin','$(SRMS_ADMIN)',@Request, @ActiveLevel=2;
EXEC dbo.Login 'student1','$(SRMS_STUDENT1)'; -- TA
EXEC dbo.SubmitRoleRequest 'student1','$(SRMS_STUDENT1)','Instructor','Teach', @ActiveLevel=2;
SET @Request = (SELECT MAX(RequestID) FROM dbo.ROLE_REQUESTS);
EXEC dbo.ApproveRoleRequest 'admin','$(SRMS_ADMIN)',@Request, @ActiveLevel=2;
EXEC dbo.Login 'student1','$(SRMS_STUDENT1)'; -- Instructor
EXEC dbo.DenyRoleRequest 'admin','$(SRMS_ADMIN)',1, @ActiveLevel=2;
EXEC dbo.Login 'student2','$(SRMS_STUDENT2)'; -- still Student
SELECT RequestID,[Status],Comments FROM dbo.ROLE_REQUESTS;
ROLLBACK;
GO
-- Writes default to the account's clearance. Pass 2 for Confidential or 3 for Secret when allowed.
-- Optional real connection: use one matching SQL role per existing login.
-- CREATE USER srms_student1 FOR LOGIN ExistingStudentLogin;
-- ALTER ROLE Role_Student ADD MEMBER srms_student1;
