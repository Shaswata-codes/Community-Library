
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

export default {
  fetch: withSupabase({ auth: ["secret:*"] }, async (req, ctx) => {
    if (req.method !== "POST") {
      return Response.json(
        { error: "Method not allowed" },
        { status: 405 }
      );
    }

    try {
      const payload = await req.json();

      if (
        payload.type !== "UPDATE" ||
        payload.table !== "reservations"
      ) {
        return Response.json({ message: "Event ignored" });
      }

      const reservation = payload.record;

      if (
        reservation.status !== "fulfilled" ||
        reservation.notified_at
      ) {
        return Response.json({
          message: "No notification required",
        });
      }

      const { data: member, error: memberError } =
        await ctx.supabaseAdmin
          .from("members")
          .select("full_name, email")
          .eq("id", reservation.member_id)
          .single();

      if (memberError || !member?.email) {
        throw new Error("Member email not found");
      }

      const { data: book, error: bookError } =
        await ctx.supabaseAdmin
          .from("books")
          .select("title, author")
          .eq("id", reservation.book_id)
          .single();

      if (bookError || !book) {
        throw new Error("Book details not found");
      }

      const resendKey = Deno.env.get("RESEND_API_KEY");

      if (!resendKey) {
        throw new Error("RESEND_API_KEY is not configured");
      }

      const emailResponse = await fetch(
        "https://api.resend.com/emails",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${resendKey}`,
          },
          body: JSON.stringify({
            from: "Community Library <onboarding@resend.dev>",
            to: [member.email],
            subject: "Your reserved book is now available!",
            html: `
              <h2>Hello ${member.full_name},</h2>
              <p>Your reserved book is now available!</p>
              <h3>${book.title}</h3>
              <p>Author: ${book.author}</p>
              <p>Please visit the library to collect your book.</p>
              <p>Thank you,<br>Community Library</p>
            `,
          }),
        }
      );

      const emailResult = await emailResponse.json();

      if (!emailResponse.ok) {
        throw new Error(
          emailResult.message || "Email delivery failed"
        );
      }

      const { error: updateError } =
        await ctx.supabaseAdmin
          .from("reservations")
          .update({ notified_at: new Date().toISOString() })
          .eq("id", reservation.id)
          .is("notified_at", null);

      if (updateError) {
        throw updateError;
      }

      return Response.json({
        success: true,
        message: "Reservation notification sent",
        email: member.email,
      });

    } catch (error) {
      console.error("Notification error:", error);

      return Response.json(
        { error: "Unable to send reservation notification" },
        { status: 500 }
      );
    }
  }),
};
