-- =====================================================================
-- CADTrack: A Relational Database System for Construction Material
-- Request, Delivery, and Inventory Tracking at CAD Custom Builders
-- Complete database script
-- Schema (3NF) -> constraints -> advanced features -> sample data
-- Target: MySQL 8.0+ / MariaDB 10.11+. Run on a clean server:
--   mysql -u root -p < cadtrack.sql
-- =====================================================================
DROP DATABASE IF EXISTS cadtrack;
CREATE DATABASE cadtrack CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
USE cadtrack;

-- ---------------------------------------------------------------------
-- 1. SCHEMA AND CONSTRAINTS
-- ---------------------------------------------------------------------
CREATE TABLE Project (
  ProjectID     INT AUTO_INCREMENT PRIMARY KEY,
  ProjectCode   VARCHAR(12)  NOT NULL,
  ProjectName   VARCHAR(100) NOT NULL,
  ClientName    VARCHAR(100) NOT NULL,
  Location      VARCHAR(150) NOT NULL,
  ProjectType   VARCHAR(12)  NOT NULL,
  StartDate     DATE NOT NULL,
  TargetEndDate DATE,
  Status        VARCHAR(10)  NOT NULL DEFAULT 'Planning',
  CONSTRAINT uq_project_code UNIQUE (ProjectCode),
  CONSTRAINT chk_project_type CHECK (ProjectType IN ('Residential','Commercial','Renovation','Cabinetry')),
  CONSTRAINT chk_project_status CHECK (Status IN ('Planning','Ongoing','On Hold','Completed')),
  CONSTRAINT chk_project_dates CHECK (TargetEndDate IS NULL OR TargetEndDate >= StartDate)
);

-- Category is a fact about the kind of material, kept once (3NF).
CREATE TABLE MaterialCategory (
  CategoryID   INT AUTO_INCREMENT PRIMARY KEY,
  CategoryName VARCHAR(50) NOT NULL,
  CONSTRAINT uq_category_name UNIQUE (CategoryName)
);

CREATE TABLE Material (
  MaterialID   INT AUTO_INCREMENT PRIMARY KEY,
  CategoryID   INT NOT NULL,
  MaterialCode VARCHAR(12)  NOT NULL,
  MaterialName VARCHAR(100) NOT NULL,
  Unit         VARCHAR(8)   NOT NULL,
  CONSTRAINT uq_material_code UNIQUE (MaterialCode),
  CONSTRAINT chk_material_unit CHECK (Unit IN ('bag','pc','cu.m','kg','sheet','length','roll','box','gal')),
  CONSTRAINT fk_material_cat FOREIGN KEY (CategoryID) REFERENCES MaterialCategory(CategoryID)
);

CREATE TABLE Supplier (
  SupplierID    INT AUTO_INCREMENT PRIMARY KEY,
  SupplierName  VARCHAR(100) NOT NULL,
  ContactPerson VARCHAR(100),
  Phone         VARCHAR(20),
  Address       VARCHAR(150),
  CONSTRAINT uq_supplier_name UNIQUE (SupplierName)
);

CREATE TABLE Employee (
  EmployeeID INT AUTO_INCREMENT PRIMARY KEY,
  FullName   VARCHAR(100) NOT NULL,
  Role       VARCHAR(12)  NOT NULL,
  CONSTRAINT chk_emp_role CHECK (Role IN ('Engineer','Foreman','Warehouse','Purchasing','Manager'))
);

-- A request header belongs to one project; its lines are in RequestItem.
CREATE TABLE MaterialRequest (
  RequestID     INT AUTO_INCREMENT PRIMARY KEY,
  ProjectID     INT NOT NULL,
  RequestedBy   INT NOT NULL,
  DateRequested DATE NOT NULL,
  DateNeeded    DATE NOT NULL,
  Status        VARCHAR(20) NOT NULL DEFAULT 'Pending',
  ApprovedBy    INT,
  DateDecided   DATE,
  CONSTRAINT chk_req_status CHECK (Status IN ('Pending','Approved','Rejected','Partially Delivered','Delivered')),
  CONSTRAINT chk_req_dates CHECK (DateNeeded >= DateRequested),
  CONSTRAINT chk_req_decided CHECK (DateDecided IS NULL OR DateDecided >= DateRequested),
  CONSTRAINT fk_req_project FOREIGN KEY (ProjectID) REFERENCES Project(ProjectID),
  CONSTRAINT fk_req_by FOREIGN KEY (RequestedBy) REFERENCES Employee(EmployeeID),
  CONSTRAINT fk_req_appr FOREIGN KEY (ApprovedBy) REFERENCES Employee(EmployeeID)
);

CREATE TABLE RequestItem (
  RequestItemID INT AUTO_INCREMENT PRIMARY KEY,
  RequestID     INT NOT NULL,
  MaterialID    INT NOT NULL,
  QtyRequested  DECIMAL(10,2) NOT NULL,
  CONSTRAINT uq_request_material UNIQUE (RequestID, MaterialID),
  CONSTRAINT chk_req_qty CHECK (QtyRequested > 0),
  CONSTRAINT fk_ri_request FOREIGN KEY (RequestID) REFERENCES MaterialRequest(RequestID),
  CONSTRAINT fk_ri_material FOREIGN KEY (MaterialID) REFERENCES Material(MaterialID)
);

-- One row per supplier delivery receipt (DR). A request may receive many.
CREATE TABLE Delivery (
  DeliveryID   INT AUTO_INCREMENT PRIMARY KEY,
  RequestID    INT NOT NULL,
  SupplierID   INT NOT NULL,
  DRNumber     VARCHAR(20) NOT NULL,
  DeliveryDate DATE NOT NULL,
  ReceivedBy   INT NOT NULL,
  CONSTRAINT uq_supplier_dr UNIQUE (SupplierID, DRNumber),
  CONSTRAINT fk_del_request FOREIGN KEY (RequestID) REFERENCES MaterialRequest(RequestID),
  CONSTRAINT fk_del_supplier FOREIGN KEY (SupplierID) REFERENCES Supplier(SupplierID),
  CONSTRAINT fk_del_recv FOREIGN KEY (ReceivedBy) REFERENCES Employee(EmployeeID)
);

CREATE TABLE DeliveryItem (
  DeliveryItemID INT AUTO_INCREMENT PRIMARY KEY,
  DeliveryID     INT NOT NULL,
  RequestItemID  INT NOT NULL,
  QtyReceived    DECIMAL(10,2) NOT NULL,
  UnitCostPHP    DECIMAL(12,2) NOT NULL,
  CONSTRAINT uq_delivery_line UNIQUE (DeliveryID, RequestItemID),
  CONSTRAINT chk_recv_qty CHECK (QtyReceived > 0),
  CONSTRAINT chk_unit_cost CHECK (UnitCostPHP >= 0),
  CONSTRAINT fk_di_delivery FOREIGN KEY (DeliveryID) REFERENCES Delivery(DeliveryID),
  CONSTRAINT fk_di_reqitem FOREIGN KEY (RequestItemID) REFERENCES RequestItem(RequestItemID)
);

-- Materials released from the site store to the work (usage).
CREATE TABLE MaterialIssue (
  IssueID    INT AUTO_INCREMENT PRIMARY KEY,
  ProjectID  INT NOT NULL,
  MaterialID INT NOT NULL,
  IssueDate  DATE NOT NULL,
  QtyIssued  DECIMAL(10,2) NOT NULL,
  IssuedBy   INT NOT NULL,
  Purpose    VARCHAR(150),
  CONSTRAINT chk_issue_qty CHECK (QtyIssued > 0),
  CONSTRAINT fk_iss_project FOREIGN KEY (ProjectID) REFERENCES Project(ProjectID),
  CONSTRAINT fk_iss_material FOREIGN KEY (MaterialID) REFERENCES Material(MaterialID),
  CONSTRAINT fk_iss_by FOREIGN KEY (IssuedBy) REFERENCES Employee(EmployeeID)
);

-- Indexes for the reporting queries named in the paper.
CREATE INDEX ix_req_project ON MaterialRequest (ProjectID, Status);
CREATE INDEX ix_issue_proj_mat ON MaterialIssue (ProjectID, MaterialID);
CREATE INDEX ix_delivery_date ON Delivery (DeliveryDate);

-- ---------------------------------------------------------------------
-- 2. ADVANCED FEATURES
-- ---------------------------------------------------------------------
DELIMITER //

-- TRIGGER: a delivery can only be logged against an approved request
-- and cannot be dated before the approval.
CREATE TRIGGER trg_delivery_check
BEFORE INSERT ON Delivery
FOR EACH ROW
BEGIN
  DECLARE v_status VARCHAR(20);
  DECLARE v_decided DATE;
  SELECT Status, DateDecided INTO v_status, v_decided
    FROM MaterialRequest WHERE RequestID = NEW.RequestID;
  IF v_status NOT IN ('Approved','Partially Delivered') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Request is not approved for delivery';
  END IF;
  IF NEW.DeliveryDate < v_decided THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Delivery date is earlier than approval date';
  END IF;
END//

-- TRIGGER: a delivery line must belong to the same request and must not
-- exceed the quantity still outstanding (no over-delivery).
CREATE TRIGGER trg_delivery_item_check
BEFORE INSERT ON DeliveryItem
FOR EACH ROW
BEGIN
  DECLARE v_del_req INT;
  DECLARE v_item_req INT;
  DECLARE v_requested DECIMAL(10,2);
  DECLARE v_received DECIMAL(10,2);
  SELECT RequestID INTO v_del_req FROM Delivery WHERE DeliveryID = NEW.DeliveryID;
  SELECT RequestID, QtyRequested INTO v_item_req, v_requested
    FROM RequestItem WHERE RequestItemID = NEW.RequestItemID;
  IF v_del_req <> v_item_req THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Item does not belong to this request';
  END IF;
  SELECT COALESCE(SUM(QtyReceived), 0) INTO v_received
    FROM DeliveryItem WHERE RequestItemID = NEW.RequestItemID;
  IF v_received + NEW.QtyReceived > v_requested THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Quantity exceeds outstanding balance';
  END IF;
END//

-- TRIGGER: after each delivery line, set the request to Partially
-- Delivered or Delivered automatically.
CREATE TRIGGER trg_request_progress
AFTER INSERT ON DeliveryItem
FOR EACH ROW
BEGIN
  DECLARE v_req INT;
  DECLARE v_open INT;
  SELECT RequestID INTO v_req FROM RequestItem WHERE RequestItemID = NEW.RequestItemID;
  SELECT COUNT(*) INTO v_open
    FROM RequestItem ri
    WHERE ri.RequestID = v_req
      AND ri.QtyRequested > (SELECT COALESCE(SUM(di.QtyReceived), 0)
                               FROM DeliveryItem di
                              WHERE di.RequestItemID = ri.RequestItemID);
  UPDATE MaterialRequest
     SET Status = IF(v_open = 0, 'Delivered', 'Partially Delivered')
   WHERE RequestID = v_req;
END//

-- TRIGGER: a project cannot issue more of a material than it has
-- received and not yet issued (no negative stock).
CREATE TRIGGER trg_issue_stock_check
BEFORE INSERT ON MaterialIssue
FOR EACH ROW
BEGIN
  DECLARE v_in DECIMAL(10,2);
  DECLARE v_out DECIMAL(10,2);
  SELECT COALESCE(SUM(di.QtyReceived), 0) INTO v_in
    FROM DeliveryItem di
    JOIN RequestItem ri     ON ri.RequestItemID = di.RequestItemID
    JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
   WHERE mr.ProjectID = NEW.ProjectID AND ri.MaterialID = NEW.MaterialID;
  SELECT COALESCE(SUM(QtyIssued), 0) INTO v_out
    FROM MaterialIssue
   WHERE ProjectID = NEW.ProjectID AND MaterialID = NEW.MaterialID;
  IF v_out + NEW.QtyIssued > v_in THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient project stock for this issue';
  END IF;
END//

-- TRIGGER: the same material cannot be requested twice for one project
-- while an earlier request for it is still awaiting approval. (Within one
-- request, uq_request_material already blocks repeats.)
CREATE TRIGGER trg_request_duplicate_check
BEFORE INSERT ON RequestItem
FOR EACH ROW
BEGIN
  DECLARE v_project INT;
  DECLARE v_dupes INT;
  SELECT ProjectID INTO v_project FROM MaterialRequest WHERE RequestID = NEW.RequestID;
  SELECT COUNT(*) INTO v_dupes
    FROM RequestItem ri
    JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
   WHERE mr.ProjectID = v_project
     AND mr.Status = 'Pending'
     AND ri.MaterialID = NEW.MaterialID
     AND ri.RequestID <> NEW.RequestID;
  IF v_dupes > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Material is already on a pending request for this project';
  END IF;
END//

-- TRIGGER: corrections to a delivery line are checked like new lines.
-- The line cannot be moved, the new total cannot exceed what was
-- requested, and a reduction cannot leave the project with negative stock.
CREATE TRIGGER trg_delivery_item_update_check
BEFORE UPDATE ON DeliveryItem
FOR EACH ROW
BEGIN
  DECLARE v_requested DECIMAL(10,2);
  DECLARE v_others DECIMAL(10,2);
  DECLARE v_project INT;
  DECLARE v_material INT;
  DECLARE v_in DECIMAL(10,2);
  DECLARE v_out DECIMAL(10,2);
  IF NEW.DeliveryID <> OLD.DeliveryID OR NEW.RequestItemID <> OLD.RequestItemID THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A delivery line cannot be moved to another delivery or item';
  END IF;
  SELECT ri.QtyRequested, mr.ProjectID, ri.MaterialID
    INTO v_requested, v_project, v_material
    FROM RequestItem ri JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
   WHERE ri.RequestItemID = NEW.RequestItemID;
  SELECT COALESCE(SUM(QtyReceived), 0) INTO v_others
    FROM DeliveryItem
   WHERE RequestItemID = NEW.RequestItemID AND DeliveryItemID <> OLD.DeliveryItemID;
  IF v_others + NEW.QtyReceived > v_requested THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Quantity exceeds outstanding balance';
  END IF;
  IF NEW.QtyReceived < OLD.QtyReceived THEN
    SELECT COALESCE(SUM(di.QtyReceived), 0) INTO v_in
      FROM DeliveryItem di
      JOIN RequestItem ri     ON ri.RequestItemID = di.RequestItemID
      JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
     WHERE mr.ProjectID = v_project AND ri.MaterialID = v_material;
    SELECT COALESCE(SUM(QtyIssued), 0) INTO v_out
      FROM MaterialIssue WHERE ProjectID = v_project AND MaterialID = v_material;
    IF v_in - OLD.QtyReceived + NEW.QtyReceived < v_out THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Correction would leave negative project stock';
    END IF;
  END IF;
END//

-- TRIGGER: after a corrected delivery line, recompute the request status.
CREATE TRIGGER trg_request_progress_update
AFTER UPDATE ON DeliveryItem
FOR EACH ROW
BEGIN
  DECLARE v_req INT;
  DECLARE v_open INT;
  SELECT RequestID INTO v_req FROM RequestItem WHERE RequestItemID = NEW.RequestItemID;
  SELECT COUNT(*) INTO v_open
    FROM RequestItem ri
    WHERE ri.RequestID = v_req
      AND ri.QtyRequested > (SELECT COALESCE(SUM(di.QtyReceived), 0)
                               FROM DeliveryItem di
                              WHERE di.RequestItemID = ri.RequestItemID);
  UPDATE MaterialRequest
     SET Status = IF(v_open = 0, 'Delivered', 'Partially Delivered')
   WHERE RequestID = v_req;
END//

-- TRIGGER: delivery lines are permanent receipt records. A wrong quantity
-- is corrected with UPDATE (checked above), never deleted.
CREATE TRIGGER trg_delivery_item_no_delete
BEFORE DELETE ON DeliveryItem
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Delivery lines cannot be deleted; correct the quantity instead';
END//

-- TRIGGER: corrections to a site issue are checked like new issues.
CREATE TRIGGER trg_issue_update_check
BEFORE UPDATE ON MaterialIssue
FOR EACH ROW
BEGIN
  DECLARE v_in DECIMAL(10,2);
  DECLARE v_others DECIMAL(10,2);
  IF NEW.ProjectID <> OLD.ProjectID OR NEW.MaterialID <> OLD.MaterialID THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An issue cannot be moved to another project or material';
  END IF;
  SELECT COALESCE(SUM(di.QtyReceived), 0) INTO v_in
    FROM DeliveryItem di
    JOIN RequestItem ri     ON ri.RequestItemID = di.RequestItemID
    JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
   WHERE mr.ProjectID = NEW.ProjectID AND ri.MaterialID = NEW.MaterialID;
  SELECT COALESCE(SUM(QtyIssued), 0) INTO v_others
    FROM MaterialIssue
   WHERE ProjectID = NEW.ProjectID AND MaterialID = NEW.MaterialID AND IssueID <> OLD.IssueID;
  IF v_others + NEW.QtyIssued > v_in THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient project stock for this issue';
  END IF;
END//

-- TRANSACTION: approve a request all-or-nothing. Only a Pending request
-- with at least one item can be approved, and only by an Engineer or
-- Manager.
CREATE PROCEDURE sp_approve_request(IN p_request INT, IN p_approver INT, IN p_date DATE)
BEGIN
  DECLARE v_status VARCHAR(20);
  DECLARE v_role VARCHAR(12);
  DECLARE v_items INT;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  START TRANSACTION;
  SELECT Status INTO v_status FROM MaterialRequest
   WHERE RequestID = p_request FOR UPDATE;
  IF v_status IS NULL OR v_status <> 'Pending' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only a Pending request can be approved';
  END IF;
  SELECT Role INTO v_role FROM Employee WHERE EmployeeID = p_approver;
  IF v_role IS NULL OR v_role NOT IN ('Engineer','Manager') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Approver must be an Engineer or Manager';
  END IF;
  SELECT COUNT(*) INTO v_items FROM RequestItem WHERE RequestID = p_request;
  IF v_items = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Request has no items';
  END IF;
  UPDATE MaterialRequest
     SET Status = 'Approved', ApprovedBy = p_approver, DateDecided = p_date
   WHERE RequestID = p_request;
  COMMIT;
END//

DELIMITER ;

-- VIEW: request lines with requested, delivered and outstanding quantity.
CREATE VIEW v_request_status AS
SELECT mr.RequestID, p.ProjectCode, mr.Status AS RequestStatus, mr.DateNeeded,
       m.MaterialCode, m.MaterialName, m.Unit,
       ri.QtyRequested,
       COALESCE(SUM(di.QtyReceived), 0) AS QtyDelivered,
       ri.QtyRequested - COALESCE(SUM(di.QtyReceived), 0) AS QtyOutstanding
FROM RequestItem ri
JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
JOIN Project p          ON p.ProjectID = mr.ProjectID
JOIN Material m         ON m.MaterialID = ri.MaterialID
LEFT JOIN DeliveryItem di ON di.RequestItemID = ri.RequestItemID
GROUP BY mr.RequestID, p.ProjectCode, mr.Status, mr.DateNeeded,
         m.MaterialCode, m.MaterialName, m.Unit, ri.RequestItemID, ri.QtyRequested;

-- VIEW: stock on hand per project and material, with cost delivered.
CREATE VIEW v_project_stock AS
SELECT p.ProjectCode, m.MaterialCode, m.MaterialName, m.Unit,
       d.QtyIn,
       COALESCE(i.QtyOut, 0) AS QtyIssued,
       d.QtyIn - COALESCE(i.QtyOut, 0) AS QtyOnHand,
       d.CostPHP
FROM (SELECT mr.ProjectID, ri.MaterialID,
             SUM(di.QtyReceived) AS QtyIn,
             CAST(SUM(di.QtyReceived * di.UnitCostPHP) AS DECIMAL(14,2)) AS CostPHP
        FROM DeliveryItem di
        JOIN RequestItem ri     ON ri.RequestItemID = di.RequestItemID
        JOIN MaterialRequest mr ON mr.RequestID = ri.RequestID
       GROUP BY mr.ProjectID, ri.MaterialID) d
JOIN Project p  ON p.ProjectID = d.ProjectID
JOIN Material m ON m.MaterialID = d.MaterialID
LEFT JOIN (SELECT ProjectID, MaterialID, SUM(QtyIssued) AS QtyOut
             FROM MaterialIssue GROUP BY ProjectID, MaterialID) i
       ON i.ProjectID = d.ProjectID AND i.MaterialID = d.MaterialID;

-- ---------------------------------------------------------------------
-- 3. SAMPLE DATA (illustrative; loaded in dependency order)
-- ---------------------------------------------------------------------
INSERT INTO Project (ProjectCode, ProjectName, ClientName, Location, ProjectType, StartDate, TargetEndDate, Status) VALUES
('CAD-26-011', 'Proposed Two Storey Residential Building with Swimming Pool and Perimeter Fence', 'Sps. R. Villanueva', 'Poblacion, Dauin, Negros Oriental', 'Residential', '2026-08-17', '2027-03-31', 'Ongoing'),
('CAD-26-014', 'Amorganda Apartment Building', 'M. Teves', 'Bacong, Negros Oriental', 'Residential', '2026-09-28', '2027-05-28', 'Ongoing'),
('CAD-26-017', 'Two Storey Commercial Building with Roof Deck', 'Seaside Cafe Co.', 'Rizal Blvd., Dumaguete City', 'Commercial', '2026-10-19', '2027-04-30', 'Ongoing'),
('CAD-26-020', 'Salaya Project', 'L. Sy', 'Calindagan, Dumaguete City', 'Commercial', '2026-12-01', '2027-02-26', 'Planning');

INSERT INTO MaterialCategory (CategoryName) VALUES
('Cement and Aggregates'), ('Steel and Rebar'), ('Masonry'), ('Lumber and Boards'),
('Electrical'), ('Plumbing'), ('Finishing'), ('Cabinet Hardware');

INSERT INTO Material (CategoryID, MaterialCode, MaterialName, Unit) VALUES
(1, 'CEM-40', 'Portland cement, 40 kg', 'bag'),
(1, 'AGG-G34', 'Gravel, 3/4 in', 'cu.m'),
(1, 'AGG-SND', 'Washed sand', 'cu.m'),
(2, 'RB-10', 'Deformed bar, 10 mm x 6 m', 'pc'),
(2, 'RB-12', 'Deformed bar, 12 mm x 6 m', 'pc'),
(2, 'TW-16', 'G.I. tie wire, #16', 'kg'),
(3, 'CHB-4', 'Concrete hollow block, 4 in', 'pc'),
(4, 'PLY-M34', 'Marine plywood, 3/4 in', 'sheet'),
(4, 'LUM-C23', 'Coco lumber, 2 x 3 x 10 ft', 'pc'),
(4, 'BRD-L18', 'Laminated board, 18 mm', 'sheet'),
(5, 'THHN-35', 'THHN wire, 3.5 mm sq (150 m)', 'roll'),
(6, 'PVC-4', 'PVC sanitary pipe, 4 in x 3 m', 'length'),
(7, 'TIL-60', 'Ceramic floor tile, 60 x 60 cm', 'box'),
(7, 'PNT-LTX', 'Latex paint, white', 'gal'),
(8, 'HNG-SC', 'Soft-close cabinet hinge', 'pc');

INSERT INTO Supplier (SupplierName, ContactPerson, Phone, Address) VALUES
('Southern Negros Builders Depot', 'A. Ramos', '0917-000-1101', 'Dumaguete City'),
('Oriental Steel and Hardware', 'B. Cuenca', '0917-000-1102', 'Sibulan, Negros Oriental'),
('Dauin Aggregates Supply', 'C. Elmido', '0917-000-1103', 'Dauin, Negros Oriental'),
('Valencia Lumber and Boards', 'D. Pinili', '0917-000-1104', 'Valencia, Negros Oriental'),
('Bayside Electrical and Plumbing', 'E. Tan', '0917-000-1105', 'Dumaguete City');

INSERT INTO Employee (FullName, Role) VALUES
('Engr. Carlo A. Dumaguing', 'Engineer'),   -- 1
('Rogelio B. Sabanal', 'Foreman'),          -- 2
('Nestor P. Alcala', 'Foreman'),            -- 3
('Marites L. Ybanez', 'Warehouse'),         -- 4
('Joan R. Catacutan', 'Purchasing'),        -- 5
('Arch. Diane C. Aldecoa', 'Manager');      -- 6

-- Requests R1-R3 approved earlier; R4 pending; R5 rejected.
INSERT INTO MaterialRequest (ProjectID, RequestedBy, DateRequested, DateNeeded, Status, ApprovedBy, DateDecided) VALUES
(1, 2, '2026-10-26', '2026-11-03', 'Approved', 1, '2026-10-27'),  -- R1 slab, 2F
(2, 3, '2026-11-02', '2026-11-09', 'Approved', 1, '2026-11-03'),  -- R2 apartment
(3, 3, '2026-11-04', '2026-11-12', 'Approved', 6, '2026-11-05'),  -- R3 commercial
(1, 2, '2026-11-16', '2026-11-24', 'Pending', NULL, NULL),        -- R4 walls 2F
(2, 3, '2026-11-10', '2026-11-17', 'Rejected', 1, '2026-11-11');  -- R5 duplicate

INSERT INTO RequestItem (RequestID, MaterialID, QtyRequested) VALUES
(1, 1, 180), (1, 2, 12), (1, 3, 10), (1, 5, 120), (1, 6, 25),     -- items 1-5
(2, 7, 600), (2, 1, 40), (2, 13, 30), (2, 12, 8),                 -- items 6-9
(3, 10, 14), (3, 15, 36), (3, 8, 4),                              -- items 10-12
(4, 7, 1500), (4, 1, 90), (4, 4, 60),                             -- items 13-15
(5, 1, 40);                                                       -- item 16

-- Deliveries. R1 is split across suppliers and dates; the trigger moves
-- R1 to Delivered, R2 to Partially Delivered, R3 to Delivered.
INSERT INTO Delivery (RequestID, SupplierID, DRNumber, DeliveryDate, ReceivedBy) VALUES
(1, 1, 'DR-50211', '2026-10-29', 4),   -- 1 cement
(1, 3, 'AQ-0938',  '2026-10-30', 4),   -- 2 aggregates
(1, 2, 'OS-7714',  '2026-10-31', 4),   -- 3 steel, partial
(1, 2, 'OS-7741',  '2026-11-04', 4),   -- 4 steel, balance
(2, 1, 'DR-50388', '2026-11-05', 4),   -- 5 CHB and cement
(2, 5, 'BE-2210',  '2026-11-06', 4),   -- 6 pipes
(3, 4, 'VL-1182',  '2026-11-07', 4),   -- 7 boards
(3, 5, 'BE-2231',  '2026-11-07', 4);   -- 8 hinges

INSERT INTO DeliveryItem (DeliveryID, RequestItemID, QtyReceived, UnitCostPHP) VALUES
(1, 1, 180, 268.00),
(2, 2, 12, 1450.00), (2, 3, 10, 1250.00),
(3, 4, 80, 298.00), (3, 5, 25, 92.00),
(4, 4, 40, 298.00),
(5, 6, 600, 16.50), (5, 7, 40, 268.00),
(6, 9, 8, 465.00),
(7, 10, 14, 2180.00), (7, 12, 4, 1620.00),
(8, 11, 36, 118.00);

-- Site issues (usage). Each passes the stock-check trigger.
INSERT INTO MaterialIssue (ProjectID, MaterialID, IssueDate, QtyIssued, IssuedBy, Purpose) VALUES
(1, 1, '2026-11-05', 150, 4, '2F slab pour, grid A-C'),
(1, 2, '2026-11-05', 11, 4, '2F slab pour, grid A-C'),
(1, 3, '2026-11-05', 9, 4, '2F slab pour, grid A-C'),
(1, 5, '2026-11-03', 120, 4, '2F slab reinforcement'),
(1, 6, '2026-11-03', 22, 4, '2F slab reinforcement'),
(2, 7, '2026-11-09', 420, 4, 'Ground-floor partition walls'),
(2, 1, '2026-11-09', 28, 4, 'CHB laying and plaster'),
(3, 10, '2026-11-10', 10, 4, 'Ground-floor shop counters'),
(3, 15, '2026-11-12', 20, 4, 'Shop counter doors');

-- Quick check after loading:
-- SELECT RequestID, Status FROM MaterialRequest;
-- SELECT * FROM v_request_status WHERE QtyOutstanding > 0;
-- SELECT * FROM v_project_stock ORDER BY ProjectCode, MaterialCode;
