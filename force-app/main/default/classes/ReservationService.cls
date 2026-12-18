/**
 * Reserves equipment items. Solves the "last wheelchair" problem: two staff members try to reserve
 * the same item at the same moment. The service locks the item rows with FOR UPDATE, rechecks the
 * status after the lock is granted, and only then writes. The second transaction waits for the
 * lock, sees the item is no longer Available and gets ITEM_NOT_AVAILABLE.
 *
 * Bulk safe: one locking query and two DML statements for any number of requests.
 * Runs in user mode, so the caller needs the CareLoop Staff permission set.
 */
public with sharing class ReservationService {
  public static final String ITEM_NOT_AVAILABLE = 'ITEM_NOT_AVAILABLE';
  public static final String ITEM_NOT_FOUND = 'ITEM_NOT_FOUND';
  public static final String DUPLICATE_IN_REQUEST = 'DUPLICATE_IN_REQUEST';
  public static final String MISSING_INPUT = 'MISSING_INPUT';
  public static final String NO_ACCESS = 'NO_ACCESS';

  public class Request {
    public Id itemId;
    public Id borrowerId;
    public Date dueDate;
    public String channel;

    public Request(Id itemId, Id borrowerId, Date dueDate, String channel) {
      this.itemId = itemId;
      this.borrowerId = borrowerId;
      this.dueDate = dueDate;
      this.channel = channel;
    }
  }

  public class Result {
    public Boolean success = false;
    public Id loanId;
    public String errorCode;
    public String message;
  }

  public class ReservationException extends CareLoopException {
  }

  /** Single reservation that throws on failure. Used by screens and the REST endpoint. */
  public static Id reserveOne(
    Id itemId,
    Id borrowerId,
    Date dueDate,
    String channel
  ) {
    Result r = reserve(
      new List<Request>{ new Request(itemId, borrowerId, dueDate, channel) }
    )[0];
    if (!r.success) {
      throw new ReservationException(r.errorCode + ': ' + r.message);
    }
    return r.loanId;
  }

  public static List<Result> reserve(List<Request> requests) {
    List<Result> results = new List<Result>();
    Set<Id> itemIds = new Set<Id>();
    for (Request req : requests) {
      Result r = new Result();
      results.add(r);
      if (req == null || req.itemId == null || req.borrowerId == null) {
        r.errorCode = MISSING_INPUT;
        r.message = 'Choose an item and a borrower.';
        continue;
      }
      itemIds.add(req.itemId);
    }
    if (itemIds.isEmpty()) {
      return results;
    }

    Map<Id, Equipment_Item__c> locked;
    try {
      locked = EquipmentItemSelector.selectForUpdate(itemIds);
    } catch (QueryException e) {
      // User mode query failed: the running user lacks access to equipment items.
      for (Result r : results) {
        if (r.errorCode == null) {
          r.errorCode = NO_ACCESS;
          r.message = 'You do not have access to reserve equipment. Ask an admin for the CareLoop Staff permission set.';
        }
      }
      return results;
    }

    Integer defaultDays = LoanPolicySelector.loanLengthDays();
    List<Loan__c> loans = new List<Loan__c>();
    List<Integer> loanToRequest = new List<Integer>();
    Map<Id, Equipment_Item__c> itemUpdates = new Map<Id, Equipment_Item__c>();

    for (Integer i = 0; i < requests.size(); i++) {
      Request req = requests[i];
      Result r = results[i];
      if (r.errorCode != null) {
        continue;
      }
      Equipment_Item__c item = locked.get(req.itemId);
      if (item == null) {
        r.errorCode = ITEM_NOT_FOUND;
        r.message = 'That item does not exist or you cannot see it.';
      } else if (itemUpdates.containsKey(item.Id)) {
        r.errorCode = DUPLICATE_IN_REQUEST;
        r.message =
          'Item ' +
          item.Asset_Tag__c +
          ' was already reserved earlier in this request.';
      } else if (item.Status__c != 'Available') {
        r.errorCode = ITEM_NOT_AVAILABLE;
        r.message =
          'Item ' +
          item.Asset_Tag__c +
          ' is no longer available. Its status is ' +
          item.Status__c +
          '.';
      } else {
        loans.add(
          new Loan__c(
            Equipment_Item__c = item.Id,
            Borrower__c = req.borrowerId,
            Status__c = 'Reserved',
            Due_Date__c = req.dueDate != null
              ? req.dueDate
              : Date.today().addDays(defaultDays),
            Channel__c = req.channel
          )
        );
        loanToRequest.add(i);
        itemUpdates.put(
          item.Id,
          new Equipment_Item__c(Id = item.Id, Status__c = 'Reserved')
        );
      }
    }

    if (!loans.isEmpty()) {
      Savepoint sp = Database.setSavepoint();
      try {
        insert as user loans;
        update as user itemUpdates.values();
      } catch (DmlException e) {
        Database.rollback(sp);
        for (Integer idx : loanToRequest) {
          results[idx].errorCode = 'SAVE_FAILED';
          results[idx].message = e.getDmlMessage(0);
        }
        return results;
      }
      for (Integer j = 0; j < loans.size(); j++) {
        Result r = results[loanToRequest[j]];
        r.success = true;
        r.loanId = loans[j].Id;
        r.message = 'Reserved.';
      }
    }
    return results;
  }
}
