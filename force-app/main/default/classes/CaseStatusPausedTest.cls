/**
 * Regression tests for the "Paused" value on Case.Status (StandardValueSet CaseStatus).
 * "Paused" is an OPEN status (IsClosed = false).
 */
@IsTest
private class CaseStatusPausedTest {
  private static final String PAUSED = 'Paused';
  private static final Integer BULK_SIZE = 200;

  @IsTest
  static void pausedIsAnActivePicklistValue() {
    Boolean found = false;
    for (
      Schema.PicklistEntry entry : Case.Status.getDescribe().getPicklistValues()
    ) {
      if (entry.getValue() == PAUSED) {
        found = true;
        Assert.isTrue(
          entry.isActive(),
          'Paused should be an active Case Status value'
        );
      }
    }
    Assert.isTrue(found, 'Paused should exist in the Case Status picklist');
  }

  @IsTest
  static void pausedIsAnOpenStatus() {
    List<CaseStatus> statuses = [
      SELECT MasterLabel, IsClosed
      FROM CaseStatus
      WHERE MasterLabel = :PAUSED
    ];
    Assert.areEqual(1, statuses.size(), 'Exactly one Paused status expected');
    Assert.isFalse(
      statuses[0].IsClosed,
      'Paused must be an open (not closed) status'
    );
  }

  @IsTest
  static void caseCanBeCreatedAsPaused() {
    Case c = new Case(Subject = 'Create as Paused', Status = PAUSED);
    insert c;

    Case saved = [
      SELECT Status, IsClosed, ClosedDate
      FROM Case
      WHERE Id = :c.Id
    ];
    Assert.areEqual(PAUSED, saved.Status, 'Status should be Paused');
    Assert.isFalse(saved.IsClosed, 'A Paused case should not be closed');
    Assert.isNull(saved.ClosedDate, 'A Paused case should have no ClosedDate');
  }

  @IsTest
  static void caseCanBeUpdatedToPausedAndResumed() {
    Case c = new Case(Subject = 'Pause and resume', Status = 'New');
    insert c;

    c.Status = PAUSED;
    update c;
    Assert.areEqual(
      PAUSED,
      [SELECT Status FROM Case WHERE Id = :c.Id].Status,
      'Should be Paused'
    );

    c.Status = 'In Progress';
    update c;
    Assert.areEqual(
      'In Progress',
      [SELECT Status FROM Case WHERE Id = :c.Id].Status,
      'Should be able to resume from Paused'
    );
  }

  @IsTest
  static void bulkCasesCanBePaused() {
    List<Case> cases = new List<Case>();
    for (Integer i = 0; i < BULK_SIZE; i++) {
      cases.add(new Case(Subject = 'Bulk ' + i, Status = 'New'));
    }
    insert cases;

    for (Case c : cases) {
      c.Status = PAUSED;
    }
    Test.startTest();
    update cases;
    Test.stopTest();

    Assert.areEqual(
      BULK_SIZE,
      [SELECT COUNT() FROM Case WHERE Status = :PAUSED AND IsClosed = FALSE],
      'All bulk cases should be Paused and open'
    );
  }

  @IsTest
  static void existingClosedStatusStillClosesCase() {
    Case paused = new Case(Subject = 'Paused stays open', Status = PAUSED);
    Case closed = new Case(Subject = 'Closed still closes', Status = 'Closed');
    insert new List<Case>{ paused, closed };

    Map<Id, Case> saved = new Map<Id, Case>(
      [
        SELECT Status, IsClosed, ClosedDate
        FROM Case
        WHERE Id IN :new Set<Id>{ paused.Id, closed.Id }
      ]
    );
    Assert.isFalse(
      saved.get(paused.Id).IsClosed,
      'Paused case should stay open'
    );
    Assert.isNull(
      saved.get(paused.Id).ClosedDate,
      'Paused case should have no ClosedDate'
    );
    Assert.isTrue(
      saved.get(closed.Id).IsClosed,
      'Closed case should still be closed'
    );
    Assert.isNotNull(
      saved.get(closed.Id).ClosedDate,
      'Closed case should still get a ClosedDate'
    );
  }
}
