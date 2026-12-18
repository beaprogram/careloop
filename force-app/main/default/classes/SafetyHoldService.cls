/**
 * Acts on a reviewer's decision about a recall match. Runs in user mode, so the reviewer needs
 * the CareLoop Safety Reviewer and CareLoop Staff permission sets.
 *
 * Confirm:
 *   - records who confirmed, when, and their notes (the official notice must have been checked)
 *   - puts every item of that model that is not Retired on Safety Hold with a reason
 *   - cancels open reservations of those items (they cannot be handed out)
 *   - creates one follow-up Task per open loan or reservation, linked to the borrower and loan
 * Reject:
 *   - records who rejected, when, and why. Nothing else changes.
 */
public with sharing class SafetyHoldService {
  private static final String NO_REVIEW_ACCESS = 'You do not have access to review recall matches. Ask an admin for the CareLoop Safety Reviewer permission set.';
  private static final Set<String> DECISION_FIELDS = new Set<String>{
    'Review_Status__c',
    'Reviewed_By__c',
    'Reviewed_On__c',
    'Review_Notes__c',
    'Checked_Official_Notice__c',
    'Items_Held__c',
    'Tasks_Created__c'
  };

  public class Outcome {
    public Integer itemsHeld = 0;
    public Integer reservationsCancelled = 0;
    public Integer tasksCreated = 0;
  }

  public class ReviewException extends CareLoopException {
  }

  public static Outcome confirm(
    Id matchId,
    String notes,
    Boolean checkedOfficialNotice
  ) {
    if (checkedOfficialNotice != true) {
      throw new ReviewException(
        'Open the official notice and compare the model, serial or lot before confirming.'
      );
    }
    if (String.isBlank(notes)) {
      throw new ReviewException('Add a note saying what you compared.');
    }
    Recall_Match__c match = lockPending(matchId);
    Outcome outcome = new Outcome();
    String holdReason = ('Recall ' +
      match.Recall_Notice__r.NID__c +
      ' confirmed by ' +
      UserInfo.getName() +
      ' on ' +
      Date.today().format())
      .left(255);

    List<Equipment_Item__c> items = [
      SELECT Id, Asset_Tag__c, Status__c
      FROM Equipment_Item__c
      WHERE
        Equipment_Model__c = :match.Equipment_Model__c
        AND Status__c NOT IN ('Retired', 'Safety Hold')
      WITH USER_MODE
      FOR UPDATE
    ];
    Map<Id, Equipment_Item__c> itemsById = new Map<Id, Equipment_Item__c>(
      items
    );
    List<Loan__c> openLoans = [
      SELECT Id, Name, Status__c, Borrower__c, Equipment_Item__r.Asset_Tag__c
      FROM Loan__c
      WHERE
        Equipment_Item__c IN :itemsById.keySet()
        AND Status__c IN ('Reserved', 'On Loan')
      WITH USER_MODE
    ];

    for (Equipment_Item__c item : items) {
      item.Status__c = 'Safety Hold';
      item.Hold_Reason__c = holdReason;
    }
    List<Loan__c> cancelled = new List<Loan__c>();
    List<Task> tasks = new List<Task>();
    for (Loan__c loan : openLoans) {
      Boolean onLoan = loan.Status__c == 'On Loan';
      if (!onLoan) {
        cancelled.add(new Loan__c(Id = loan.Id, Status__c = 'Cancelled'));
      }
      tasks.add(
        new Task(
          WhoId = loan.Borrower__c,
          WhatId = loan.Id,
          OwnerId = UserInfo.getUserId(),
          Subject = ('Safety follow-up: recall ' +
            match.Recall_Notice__r.NID__c +
            ' (' +
            loan.Equipment_Item__r.Asset_Tag__c +
            ')')
            .left(255),
          Description = followUpText(match, onLoan),
          ActivityDate = Date.today().addDays(1),
          Priority = 'High',
          Status = 'Not Started'
        )
      );
    }

    match.Review_Status__c = 'Confirmed';
    match.Reviewed_By__c = UserInfo.getUserId();
    match.Reviewed_On__c = Datetime.now();
    match.Review_Notes__c = notes.left(4000);
    match.Checked_Official_Notice__c = true;
    match.Items_Held__c = items.size();
    match.Tasks_Created__c = tasks.size();

    update as user items;
    update as user cancelled;
    insert as user tasks;
    update as user stripRelationships(match);

    outcome.itemsHeld = items.size();
    outcome.reservationsCancelled = cancelled.size();
    outcome.tasksCreated = tasks.size();
    return outcome;
  }

  public static void reject(Id matchId, String notes) {
    if (String.isBlank(notes)) {
      throw new ReviewException('Add a note saying why this is not a match.');
    }
    Recall_Match__c match = lockPending(matchId);
    match.Review_Status__c = 'Rejected';
    match.Reviewed_By__c = UserInfo.getUserId();
    match.Reviewed_On__c = Datetime.now();
    match.Review_Notes__c = notes.left(4000);
    update as user stripRelationships(match);
  }

  private static Recall_Match__c lockPending(Id matchId) {
    // Staff can read matches but only reviewers may decide them.
    if (
      !Recall_Match__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isUpdateable()
    ) {
      throw new ReviewException(NO_REVIEW_ACCESS);
    }
    List<Recall_Match__c> rows;
    try {
      rows = [
        SELECT
          Id,
          Review_Status__c,
          Equipment_Model__c,
          Recall_Notice__c,
          Recall_Notice__r.NID__c,
          Recall_Notice__r.Source_URL__c
        FROM Recall_Match__c
        WHERE Id = :matchId
        WITH USER_MODE
        FOR UPDATE
      ];
    } catch (QueryException e) {
      throw new ReviewException(NO_REVIEW_ACCESS);
    }
    if (rows.isEmpty()) {
      throw new ReviewException(
        'That match does not exist or you cannot see it.'
      );
    }
    if (rows[0].Review_Status__c != 'Pending Review') {
      throw new ReviewException(
        'This match was already reviewed. Its status is ' +
          rows[0].Review_Status__c +
          '.'
      );
    }
    return rows[0];
  }

  /** Copies only the decision fields that were set, so the update leaves the rest alone. */
  private static Recall_Match__c stripRelationships(Recall_Match__c m) {
    Recall_Match__c result = new Recall_Match__c(Id = m.Id);
    Map<String, Object> populated = m.getPopulatedFieldsAsMap();
    for (String field : DECISION_FIELDS) {
      if (populated.containsKey(field)) {
        result.put(field, populated.get(field));
      }
    }
    return result;
  }

  private static String followUpText(Recall_Match__c match, Boolean onLoan) {
    String link = match.Recall_Notice__r.Source_URL__c == null
      ? 'see the recall notice record'
      : match.Recall_Notice__r.Source_URL__c;
    String action = onLoan
      ? 'The borrower has this item at home. Contact them to arrange a swap or return, and follow the official notice.'
      : 'The reservation was cancelled because the item is on safety hold. Contact the borrower to offer another item.';
    return action +
      '\nOfficial notice: ' +
      link +
      '\nCareLoop is a demo and not a source of safety advice.';
  }
}
