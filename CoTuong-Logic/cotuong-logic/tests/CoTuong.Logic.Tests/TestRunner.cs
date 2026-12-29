namespace CoTuong.Logic.Tests;

public sealed class TestRunner
{
    private int _passed, _failed;

    public void Test(string name, Action body)
    {
        try { body(); _passed++; }
        catch (Exception ex) { _failed++; Console.WriteLine($"FAIL {name}: {ex.Message}"); }
    }

    public static void Eq<T>(T expected, T actual, string what = "")
    {
        if (!EqualityComparer<T>.Default.Equals(expected, actual))
            throw new Exception($"{what} mong đợi {expected}, nhận {actual}");
    }

    public static void True(bool condition, string what = "điều kiện sai")
    {
        if (!condition) throw new Exception(what);
    }

    public int Report()
    {
        Console.WriteLine($"Đạt {_passed}, lỗi {_failed}");
        return _failed == 0 ? 0 : 1;
    }
}
