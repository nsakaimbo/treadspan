#include "../src/SessionTransfer.h"
#include <cassert>

int main() {
    using Action = SessionTransfer::Action;
    SessionTransfer transfer;
    assert(transfer.next(1, 0) == Action::Idle);
    transfer.subscribe(7);
    assert(transfer.next(0, 0) == Action::Done);
    assert(transfer.next(0, 1) == Action::Idle);
    // A new walk after an empty initial sync wakes the existing subscriber.
    assert(transfer.next(1, 2) == Action::Send);
    transfer.acknowledge(8);
    assert(transfer.next(2, 3) == Action::Idle);
    transfer.acknowledge(7);
    transfer.acknowledge(7);
    assert(transfer.next(2, 4) == Action::Send);
    assert(transfer.sessionIndex() == 1);
    transfer.unsubscribe(7);
    assert(transfer.next(2, 5) == Action::Idle);
    transfer.subscribe(9);
    assert(transfer.next(2, 6) == Action::Send);
    assert(transfer.sessionIndex() == 0);
    assert(transfer.next(2, 30006) == Action::Disconnect);
    transfer.subscribe(10);
    for (unsigned i = 0; i < 37; ++i) {
        assert(transfer.next(37, 30007 + i) == Action::Send);
        assert(transfer.sessionIndex() == i);
        transfer.acknowledge(10);
    }
    assert(transfer.next(37, 30100) == Action::Done);
    assert(transfer.next(0, 30101) == Action::Idle);
    assert(transfer.next(1, 30102) == Action::Send);
    transfer.acknowledge(10);
    assert(transfer.next(1, 30103) == Action::Done);
}
