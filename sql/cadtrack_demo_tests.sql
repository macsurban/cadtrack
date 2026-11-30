-- CADTrack demo tests. Run after a clean load of cadtrack.sql:
--   mysql -u root -p --force -t cadtrack < cadtrack_demo_tests.sql
USE cadtrack;

SELECT 'CASE 1: RequestItem with QtyRequested = 0 (expect CHECK chk_req_qty to reject)' AS test;
INSERT INTO RequestItem (RequestID, MaterialID, QtyRequested) VALUES (4, 14, 0);

SELECT 'CASE 2: duplicate MaterialCode CEM-40 (expect UNIQUE uq_material_code to reject)' AS test;
INSERT INTO Material (CategoryID, MaterialCode, MaterialName, Unit) VALUES (1, 'CEM-40', 'Cement duplicate', 'bag');

SELECT 'CASE 3: Foreman tries to approve R4 (expect error, R4 stays Pending)' AS test;
CALL sp_approve_request(4, 2, '2026-11-17');
SELECT RequestID, Status, ApprovedBy FROM MaterialRequest WHERE RequestID = 4;

SELECT 'CASE 4: Engineer approves R4 (expect Approved)' AS test;
CALL sp_approve_request(4, 1, '2026-11-17');
SELECT RequestID, Status, ApprovedBy, DateDecided FROM MaterialRequest WHERE RequestID = 4;

SELECT 'CASE 5: approve R4 a second time (expect error, rollback)' AS test;
CALL sp_approve_request(4, 6, '2026-11-18');
SELECT RequestID, Status, ApprovedBy FROM MaterialRequest WHERE RequestID = 4;

SELECT 'CASE 6: delivery against rejected R5 (expect trigger to reject)' AS test;
INSERT INTO Delivery (RequestID, SupplierID, DRNumber, DeliveryDate, ReceivedBy) VALUES (5, 1, 'DR-50999', '2026-11-12', 4);

SELECT 'CASE 7: delivery for R4 dated before its approval (expect trigger to reject)' AS test;
INSERT INTO Delivery (RequestID, SupplierID, DRNumber, DeliveryDate, ReceivedBy) VALUES (4, 1, 'DR-50601', '2026-11-16', 4);

SELECT 'CASE 8: partial delivery of 1,000 of 1,500 CHB for R4 (expect Partially Delivered)' AS test;
INSERT INTO Delivery (RequestID, SupplierID, DRNumber, DeliveryDate, ReceivedBy) VALUES (4, 1, 'DR-50602', '2026-11-19', 4);
SET @d1 = LAST_INSERT_ID();
INSERT INTO DeliveryItem (DeliveryID, RequestItemID, QtyReceived, UnitCostPHP) VALUES (@d1, 13, 1000, 16.50);
SELECT RequestID, Status FROM MaterialRequest WHERE RequestID = 4;

SELECT 'CASE 9: deliver 600 more CHB when only 500 are outstanding (expect trigger to reject)' AS test;
INSERT INTO Delivery (RequestID, SupplierID, DRNumber, DeliveryDate, ReceivedBy) VALUES (4, 1, 'DR-50610', '2026-11-20', 4);
SET @d2 = LAST_INSERT_ID();
INSERT INTO DeliveryItem (DeliveryID, RequestItemID, QtyReceived, UnitCostPHP) VALUES (@d2, 13, 600, 16.50);
SELECT MaterialCode, QtyRequested, QtyDelivered, QtyOutstanding FROM v_request_status WHERE RequestID = 4 AND MaterialCode = 'CHB-4';

SELECT 'CASE 10: deliver the balance of R4 (expect Delivered)' AS test;
INSERT INTO DeliveryItem (DeliveryID, RequestItemID, QtyReceived, UnitCostPHP) VALUES (@d2, 13, 500, 16.50), (@d2, 14, 90, 268.00), (@d2, 15, 60, 205.00);
SELECT RequestID, Status FROM MaterialRequest WHERE RequestID = 4;

SELECT 'CASE 11: issue 200 CHB to CAD-26-014 when 180 are on hand (expect trigger to reject)' AS test;
INSERT INTO MaterialIssue (ProjectID, MaterialID, IssueDate, QtyIssued, IssuedBy, Purpose) VALUES (2, 7, '2026-11-20', 200, 4, 'Perimeter fence');
SELECT ProjectCode, MaterialCode, QtyIn, QtyIssued, QtyOnHand FROM v_project_stock WHERE ProjectCode = 'CAD-26-014' AND MaterialCode = 'CHB-4';

SELECT 'CASE 12: delivery line that belongs to another request (expect trigger to reject)' AS test;
INSERT INTO DeliveryItem (DeliveryID, RequestItemID, QtyReceived, UnitCostPHP) VALUES (@d2, 8, 5, 650.00);

SELECT 'CASE 13: file R6 for CAD-26-011 with 10 gal latex paint (expect accepted, Pending)' AS test;
INSERT INTO MaterialRequest (ProjectID, RequestedBy, DateRequested, DateNeeded) VALUES (1, 2, '2026-11-20', '2026-11-27');
SET @r6 = LAST_INSERT_ID();
INSERT INTO RequestItem (RequestID, MaterialID, QtyRequested) VALUES (@r6, 14, 10);
SELECT RequestID, Status FROM MaterialRequest WHERE RequestID = @r6;

SELECT 'CASE 14: second request R7 for the same paint on the same project while R6 is Pending (expect trigger to reject)' AS test;
INSERT INTO MaterialRequest (ProjectID, RequestedBy, DateRequested, DateNeeded) VALUES (1, 3, '2026-11-20', '2026-11-28');
SET @r7 = LAST_INSERT_ID();
INSERT INTO RequestItem (RequestID, MaterialID, QtyRequested) VALUES (@r7, 14, 5);
SELECT COUNT(*) AS R7_items FROM RequestItem WHERE RequestID = @r7;

SELECT 'CASE 15: edit an R4 CHB delivery line from 1,000 to 1,200 so the total exceeds 1,500 (expect trigger to reject)' AS test;
UPDATE DeliveryItem SET QtyReceived = 1200 WHERE DeliveryID = @d1 AND RequestItemID = 13;
SELECT MaterialCode, QtyRequested, QtyDelivered FROM v_request_status WHERE RequestID = 4 AND MaterialCode = 'CHB-4';

SELECT 'CASE 16: correct an R4 CHB line from 500 to 450 (expect accepted; R4 back to Partially Delivered)' AS test;
UPDATE DeliveryItem SET QtyReceived = 450 WHERE DeliveryID = @d2 AND RequestItemID = 13;
SELECT RequestID, Status FROM MaterialRequest WHERE RequestID = 4;
SELECT MaterialCode, QtyDelivered, QtyOutstanding FROM v_request_status WHERE RequestID = 4 AND MaterialCode = 'CHB-4';

SELECT 'CASE 17: cut the R1 cement receipt from 180 to 50 bags; with the 90 from R4 that leaves 140 received against 150 used (expect trigger to reject)' AS test;
UPDATE DeliveryItem SET QtyReceived = 50 WHERE DeliveryID = 1 AND RequestItemID = 1;
SELECT ProjectCode, MaterialCode, QtyIn, QtyIssued, QtyOnHand FROM v_project_stock WHERE ProjectCode = 'CAD-26-011' AND MaterialCode = 'CEM-40';

SELECT 'CASE 18: edit a CHB issue on CAD-26-014 from 420 to 700 when 600 were received (expect trigger to reject)' AS test;
UPDATE MaterialIssue SET QtyIssued = 700 WHERE ProjectID = 2 AND MaterialID = 7;
SELECT ProjectCode, MaterialCode, QtyIn, QtyIssued, QtyOnHand FROM v_project_stock WHERE ProjectCode = 'CAD-26-014' AND MaterialCode = 'CHB-4';

SELECT 'CASE 19: delete a delivery line (expect trigger to reject)' AS test;
DELETE FROM DeliveryItem WHERE DeliveryID = 1 AND RequestItemID = 1;
SELECT COUNT(*) AS delivery_lines FROM DeliveryItem;
