/**
 * Hands out reserved items, takes items back and cancels reservations. Used by the legacy
 * Visualforce checkout page and by the Lightning checkout component, so both screens share
 * one set of rules. Loans and items are locked with FOR UPDATE and their status is rechecked.
 *
 * Status changes:
 *   checkOut:   Loan Reserved -> On Loan,   Item Reserved -> On Loan
 *   returnLoan: Loan On Loan  -> Returned,  Item On Loan  -> Inspection
 *   cancel:     Loan Reserved -> Cancelled, Item Reserved -> Available
 */
public with sharing class CheckoutService {
  public static final String WRONG_STATUS = 'WRONG_STATUS';
  public static final String NOT_FOUND = 'NOT_FOUND';
  public static final String NO_ACCESS = 'NO_ACCESS';

  private static final Transition CHECK_OUT = new Transition(
    'Reserved',
    'On Loan',
    'Reserved',
    'On Loan',
    'Checked out'
  );
  private static final Transition RETURN_LOAN = new Transition(
    'On Loan',
    'Returned',
    'On Loan',
    'Inspection',
    'Returned'
  );
  private static final Transition CANCEL = new Transition(
    'Reserved',
    'Cancelled',
    'Reserved',
    'Available',
    'Cancelled'
  );

  public class Result {
    public Id loanId;
    public Boolean success = false;
    public String errorCode;
    public String message;
  }

  private with sharing class Transition {
    String loanFrom;
    String loanTo;
    String itemFrom;
    String itemTo;
    String verb;
    Transition(
      String loanFrom,
      String loanTo,
      String itemFrom,
      String itemTo,
      String verb
    ) {
      this.loanFrom = loanFrom;
      this.loanTo = loanTo;
      this.itemFrom = itemFrom;
      this.itemTo = itemTo;
      this.verb = verb;
    }
  }

  /** Records locked for one call, plus the updates waiting to be saved. */
  private with sharing class Work {
    Map<Id, Loan__c> loans;
    Map<Id, Equipment_Item__c> items;
    Map<Id, Loan__c> loanUpdates = new Map<Id, Loan__c>();
    Map<Id, Equipment_Item__c> itemUpdates = new Map<Id, Equipment_Item__c>();
    List<Result> pending = new List<Result>();
  }

  public static List<Result> checkOut(List<Id> loanIds, String channel) {
    return apply(loanIds, CHECK_OUT, channel);
  }

  public static List<Result> returnLoans(List<Id> loanIds) {
    return apply(loanIds, RETURN_LOAN, null);
  }

  public static List<Result> cancel(List<Id> loanIds) {
    return apply(loanIds, CANCEL, null);
  }

  private static List<Result> apply(
    List<Id> loanIds,
    Transition t,
    String channel
  ) {
    List<Result> results = new List<Result>();
    Set<Id> ids = new Set<Id>();
    for (Id loanId : loanIds) {
      Result r = new Result();
      r.loanId = loanId;
      results.add(r);
      if (loanId != null) {
        ids.add(loanId);
      }
    }
    Work work = lock(ids);
    if (work == null) {
      return fail(
        results,
        NO_ACCESS,
        'You do not have access to loans. Ask an admin for the CareLoop Staff permission set.'
      );
    }
    for (Result r : results) {
      check(r, work, t, channel);
    }
    save(work);
    return results;
  }

  /** Locks the loans and their items. Returns null when the user cannot read them. */
  private static Work lock(Set<Id> loanIds) {
    Work work = new Work();
    try {
      work.loans = LoanSelector.selectForUpdate(loanIds);
      Set<Id> itemIds = new Set<Id>();
      for (Loan__c l : work.loans.values()) {
        itemIds.add(l.Equipment_Item__c);
      }
      work.items = EquipmentItemSelector.selectForUpdate(itemIds);
    } catch (QueryException e) {
      return null;
    }
    return work;
  }

  /** Rechecks one loan after the lock and queues its updates when the status is right. */
  private static void check(Result r, Work work, Transition t, String channel) {
    Loan__c loan = r.loanId == null ? null : work.loans.get(r.loanId);
    if (loan == null) {
      setError(r, NOT_FOUND, 'Loan not found, or you cannot see it.');
      return;
    }
    Equipment_Item__c item = work.items.get(loan.Equipment_Item__c);
    String problem = statusProblem(loan, item, t, work);
    if (problem != null) {
      setError(r, WRONG_STATUS, problem);
      return;
    }
    Loan__c loanUpdate = new Loan__c(Id = loan.Id, Status__c = t.loanTo);
    if (t === CHECK_OUT && String.isNotBlank(channel)) {
      loanUpdate.Checkout_Channel__c = channel;
    }
    work.loanUpdates.put(loan.Id, loanUpdate);
    String itemTo = item.Status__c == 'Safety Hold' ? 'Safety Hold' : t.itemTo;
    work.itemUpdates.put(
      item.Id,
      new Equipment_Item__c(Id = item.Id, Status__c = itemTo)
    );
    r.message = t.verb + ' ' + loan.Name + ' (' + item.Asset_Tag__c + ').';
    work.pending.add(r);
  }

  private static String statusProblem(
    Loan__c loan,
    Equipment_Item__c item,
    Transition t,
    Work work
  ) {
    if (work.loanUpdates.containsKey(loan.Id)) {
      return loan.Name + ' appears twice in this request.';
    }
    if (loan.Status__c != t.loanFrom) {
      return loan.Name +
        ' is ' +
        loan.Status__c +
        ', not ' +
        t.loanFrom +
        '. Refresh the list.';
    }
    // A returned item that went on safety hold while out stays on hold (see SafetyHoldService).
    Boolean heldReturn =
      t === RETURN_LOAN &&
      item != null &&
      item.Status__c == 'Safety Hold';
    if (item == null || (item.Status__c != t.itemFrom && !heldReturn)) {
      return 'Item for ' +
        loan.Name +
        ' is ' +
        (item == null ? 'missing' : item.Status__c) +
        ', not ' +
        t.itemFrom +
        '.';
    }
    return null;
  }

  /** Saves all queued updates together, or none of them. */
  private static void save(Work work) {
    if (work.loanUpdates.isEmpty()) {
      return;
    }
    Savepoint sp = Database.setSavepoint();
    try {
      update as user work.loanUpdates.values();
      update as user work.itemUpdates.values();
    } catch (DmlException e) {
      Database.rollback(sp);
      fail(work.pending, 'SAVE_FAILED', e.getDmlMessage(0));
      return;
    }
    for (Result r : work.pending) {
      r.success = true;
    }
  }

  private static void setError(Result r, String code, String message) {
    r.errorCode = code;
    r.message = message;
  }

  private static List<Result> fail(
    List<Result> results,
    String code,
    String message
  ) {
    for (Result r : results) {
      setError(r, code, message);
    }
    return results;
  }
}
