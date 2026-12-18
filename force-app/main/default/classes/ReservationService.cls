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
        setError(r, MISSING_INPUT, 'Choose an item and a borrower.');
      } else {
        itemIds.add(req.itemId);
      }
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
          setError(
            r,
            NO_ACCESS,
            'You do not have access to reserve equipment. Ask an admin for the CareLoop Staff permission set.'
          );
        }
      }
      return results;
    }
    Plan plan = new Plan(LoanPolicySelector.loanLengthDays());
    for (Integer i = 0; i < requests.size(); i++) {
      if (results[i].errorCode == null) {
        plan.decide(i, requests[i], results[i], locked.get(requests[i].itemId));
      }
    }
    plan.save(results);
    return results;
  }

  /** Loans and item updates to write, built after the lock is held. */
  private with sharing class Plan {
    Integer defaultDays;
    List<Loan__c> loans = new List<Loan__c>();
    List<Integer> loanToRequest = new List<Integer>();
    Map<Id, Equipment_Item__c> itemUpdates = new Map<Id, Equipment_Item__c>();

    Plan(Integer defaultDays) {
      this.defaultDays = defaultDays;
    }

    void decide(Integer index, Request req, Result r, Equipment_Item__c item) {
      if (item == null) {
        setError(
          r,
          ITEM_NOT_FOUND,
          'That item does not exist or you cannot see it.'
        );
      } else if (itemUpdates.containsKey(item.Id)) {
        setError(
          r,
          DUPLICATE_IN_REQUEST,
          'Item ' +
            item.Asset_Tag__c +
            ' was already reserved earlier in this request.'
        );
      } else if (item.Status__c != 'Available') {
        setError(
          r,
          ITEM_NOT_AVAILABLE,
          'Item ' +
            item.Asset_Tag__c +
            ' is no longer available. Its status is ' +
            item.Status__c +
            '.'
        );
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
        loanToRequest.add(index);
        itemUpdates.put(
          item.Id,
          new Equipment_Item__c(Id = item.Id, Status__c = 'Reserved')
        );
      }
    }

    void save(List<Result> results) {
      if (loans.isEmpty()) {
        return;
      }
      Savepoint sp = Database.setSavepoint();
      try {
        insert as user loans;
        update as user itemUpdates.values();
      } catch (DmlException e) {
        Database.rollback(sp);
        for (Integer idx : loanToRequest) {
          setError(results[idx], 'SAVE_FAILED', e.getDmlMessage(0));
        }
        return;
      }
      for (Integer j = 0; j < loans.size(); j++) {
        Result r = results[loanToRequest[j]];
        r.success = true;
        r.loanId = loans[j].Id;
        r.message = 'Reserved.';
      }
    }
  }

  private static void setError(Result r, String code, String message) {
    r.errorCode = code;
    r.message = message;
  }
}
