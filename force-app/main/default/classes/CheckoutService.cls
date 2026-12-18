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

  public class Result {
    public Id loanId;
    public Boolean success = false;
    public String errorCode;
    public String message;
  }

  private class Transition {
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

    Map<Id, Loan__c> loans;
    Map<Id, Equipment_Item__c> items;
    try {
      loans = LoanSelector.selectForUpdate(ids);
      Set<Id> itemIds = new Set<Id>();
      for (Loan__c l : loans.values()) {
        itemIds.add(l.Equipment_Item__c);
      }
      items = EquipmentItemSelector.selectForUpdate(itemIds);
    } catch (QueryException e) {
      for (Result r : results) {
        r.errorCode = NO_ACCESS;
        r.message = 'You do not have access to loans. Ask an admin for the CareLoop Staff permission set.';
      }
      return results;
    }

    Map<Id, Loan__c> loanUpdates = new Map<Id, Loan__c>();
    Map<Id, Equipment_Item__c> itemUpdates = new Map<Id, Equipment_Item__c>();
    List<Result> pending = new List<Result>();
    for (Result r : results) {
      Loan__c loan = r.loanId == null ? null : loans.get(r.loanId);
      if (loan == null) {
        r.errorCode = NOT_FOUND;
        r.message = 'Loan not found, or you cannot see it.';
        continue;
      }
      Equipment_Item__c item = items.get(loan.Equipment_Item__c);
      if (loanUpdates.containsKey(loan.Id)) {
        r.errorCode = WRONG_STATUS;
        r.message = loan.Name + ' appears twice in this request.';
      } else if (loan.Status__c != t.loanFrom) {
        r.errorCode = WRONG_STATUS;
        r.message =
          loan.Name +
          ' is ' +
          loan.Status__c +
          ', not ' +
          t.loanFrom +
          '. Refresh the list.';
      } else if (item == null || item.Status__c != t.itemFrom) {
        r.errorCode = WRONG_STATUS;
        r.message =
          'Item for ' +
          loan.Name +
          ' is ' +
          (item == null ? 'missing' : item.Status__c) +
          ', not ' +
          t.itemFrom +
          '.';
      } else {
        Loan__c loanUpdate = new Loan__c(Id = loan.Id, Status__c = t.loanTo);
        if (t === CHECK_OUT && String.isNotBlank(channel)) {
          loanUpdate.Checkout_Channel__c = channel;
        }
        loanUpdates.put(loan.Id, loanUpdate);
        itemUpdates.put(
          item.Id,
          new Equipment_Item__c(Id = item.Id, Status__c = t.itemTo)
        );
        r.message = t.verb + ' ' + loan.Name + ' (' + item.Asset_Tag__c + ').';
        pending.add(r);
      }
    }

    if (!loanUpdates.isEmpty()) {
      Savepoint sp = Database.setSavepoint();
      try {
        update as user loanUpdates.values();
        update as user itemUpdates.values();
      } catch (DmlException e) {
        Database.rollback(sp);
        for (Result r : pending) {
          r.errorCode = 'SAVE_FAILED';
          r.message = e.getDmlMessage(0);
        }
        return results;
      }
      for (Result r : pending) {
        r.success = true;
      }
    }
    return results;
  }
}
